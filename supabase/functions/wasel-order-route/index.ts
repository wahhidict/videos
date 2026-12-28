const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function getDefaultPublishableKey(): string | null {
  const raw = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (!raw) return null;
  try {
    const keys = JSON.parse(raw) as Record<string, unknown>;
    const key = keys.default;
    return typeof key === "string" && key.length > 0 ? key : null;
  } catch {
    return null;
  }
}

function getServiceCredential(): { apiKey: string; authorization?: string } | null {
  // Legacy service-role JWT is supported for projects that have not migrated
  // Edge Function secrets to the new sb_secret_* API key format.
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) {
    return { apiKey: legacy, authorization: `Bearer ${legacy}` };
  }

  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (!raw) return null;

  try {
    const keys = JSON.parse(raw) as Record<string, unknown>;
    const candidate = keys["wasel-backend"] ?? keys.default;
    if (typeof candidate !== "string" || !candidate.startsWith("sb_secret_")) {
      return null;
    }
    // New secret API keys belong in apikey only; they are not user JWTs.
    return { apiKey: candidate };
  } catch {
    return null;
  }
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")?.replace(/\/+$/, "");
  const authorization = req.headers.get("Authorization");
  const bearerMatch = authorization?.match(/^Bearer\s+([^\s]+)$/i);
  if (!supabaseUrl || !bearerMatch) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  const publishableKey = req.headers.get("apikey") ?? getDefaultPublishableKey();
  if (!publishableKey) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  // Verify the access token against Supabase Auth. Do not authorize from
  // user_metadata or from unverified JWT payload claims.
  let authResponse: Response;
  try {
    authResponse = await fetch(`${supabaseUrl}/auth/v1/user`, {
      method: "GET",
      headers: {
        "apikey": publishableKey,
        "Authorization": `Bearer ${bearerMatch[1]}`,
        "Accept": "application/json",
      },
    });
  } catch {
    return jsonResponse({ error: "authentication_service_unavailable" }, 503);
  }

  if (!authResponse.ok) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  let authUser: { id?: unknown };
  try {
    authUser = await authResponse.json();
  } catch {
    return jsonResponse({ error: "unauthorized" }, 401);
  }
  if (!isUuid(authUser.id)) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  const contentLength = Number(req.headers.get("content-length") ?? "0");
  if (Number.isFinite(contentLength) && contentLength > 2048) {
    return jsonResponse({ error: "request_too_large" }, 413);
  }

  let body: { orderId?: unknown };
  try {
    body = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, 400);
  }
  if (!body || !isUuid(body.orderId)) {
    return jsonResponse({ error: "invalid_order_id" }, 400);
  }

  const serviceCredential = getServiceCredential();
  if (!serviceCredential) {
    // Fail closed; never fall back to a client key or expose database access.
    return jsonResponse({ error: "route_service_not_configured" }, 503);
  }

  const rpcHeaders: Record<string, string> = {
    "apikey": serviceCredential.apiKey,
    "Content-Type": "application/json",
    "Accept": "application/json",
  };
  if (serviceCredential.authorization) {
    rpcHeaders.Authorization = serviceCredential.authorization;
  }

  let routeResponse: Response;
  try {
    routeResponse = await fetch(
      `${supabaseUrl}/rest/v1/rpc/wasel_order_route`,
      {
        method: "POST",
        headers: rpcHeaders,
        body: JSON.stringify({
          p_auth_user_id: authUser.id,
          p_order_id: body.orderId,
        }),
      },
    );
  } catch {
    return jsonResponse({ error: "routing_service_unavailable" }, 503);
  }

  if (!routeResponse.ok) {
    // Do not return or log database response bodies, credentials, or user data.
    console.error("wasel-order-route RPC failed", routeResponse.status);
    return jsonResponse({ error: "routing_service_unavailable" }, 503);
  }

  let rows: unknown;
  try {
    rows = await routeResponse.json();
  } catch {
    return jsonResponse({ error: "routing_service_unavailable" }, 503);
  }

  if (!Array.isArray(rows) || rows.length === 0) {
    // Same response for an inaccessible order and an order without a valid
    // routable path, avoiding an order-existence/authorization oracle.
    return jsonResponse({ error: "route_unavailable" }, 404);
  }

  const route = rows[0] as Record<string, unknown>;
  const numericFields = [
    route.distance_m,
    route.duration_s,
    route.snap_from_m,
    route.snap_to_m,
  ];
  if (
    !route.route_geojson ||
    numericFields.some((value) => typeof value !== "number" || !Number.isFinite(value))
  ) {
    return jsonResponse({ error: "route_unavailable" }, 404);
  }

  return jsonResponse({
    route: route.route_geojson,
    distanceMeters: route.distance_m,
    durationSeconds: route.duration_s,
    snapFromMeters: route.snap_from_m,
    snapToMeters: route.snap_to_m,
  });
});
