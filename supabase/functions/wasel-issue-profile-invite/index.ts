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

function getPublishableKey(req: Request): string | null {
  const requestKey = req.headers.get("apikey");
  if (requestKey) return requestKey;
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}");
    return typeof keys.default === "string" ? keys.default : null;
  } catch {
    return null;
  }
}

function getServiceCredential(): { apiKey: string; authorization?: string } | null {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return { apiKey: legacy, authorization: `Bearer ${legacy}` };
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}") as Record<string, unknown>;
    const candidate = keys["wasel-backend"] ?? keys.default;
    if (typeof candidate === "string" && candidate.startsWith("sb_secret_")) {
      return { apiKey: candidate };
    }
  } catch {
    return null;
  }
  return null;
}

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes, (value) => value.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return jsonResponse({ error: "method_not_allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")?.replace(/\/+$/, "");
  const bearer = req.headers.get("Authorization")?.match(/^Bearer\s+([^\s]+)$/i)?.[1];
  const publishableKey = getPublishableKey(req);
  if (!supabaseUrl || !bearer || !publishableKey) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  const contentLength = Number(req.headers.get("content-length") ?? "0");
  if (Number.isFinite(contentLength) && contentLength > 2048) {
    return jsonResponse({ error: "request_too_large" }, 413);
  }

  let body: { appUserId?: unknown };
  try { body = await req.json(); }
  catch { return jsonResponse({ error: "invalid_json" }, 400); }
  if (!body || !isUuid(body.appUserId)) {
    return jsonResponse({ error: "invalid_profile_id" }, 400);
  }

  let authResponse: Response;
  try {
    authResponse = await fetch(`${supabaseUrl}/auth/v1/user`, {
      headers: {
        "apikey": publishableKey,
        "Authorization": `Bearer ${bearer}`,
        "Accept": "application/json",
      },
    });
  } catch {
    return jsonResponse({ error: "authentication_service_unavailable" }, 503);
  }
  if (!authResponse.ok) return jsonResponse({ error: "unauthorized" }, 401);

  const authUser = await authResponse.json().catch(() => null) as { id?: unknown } | null;
  if (!authUser || !isUuid(authUser.id)) return jsonResponse({ error: "unauthorized" }, 401);

  const serviceCredential = getServiceCredential();
  if (!serviceCredential) return jsonResponse({ error: "invite_service_not_configured" }, 503);

  const inviteToken = toHex(crypto.getRandomValues(new Uint8Array(32)));
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(inviteToken));
  const tokenHash = toHex(new Uint8Array(digest));
  const expiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString();

  const rpcHeaders: Record<string, string> = {
    "apikey": serviceCredential.apiKey,
    "Content-Type": "application/json",
    "Accept": "application/json",
  };
  if (serviceCredential.authorization) rpcHeaders.Authorization = serviceCredential.authorization;

  let rpcResponse: Response;
  try {
    rpcResponse = await fetch(
      `${supabaseUrl}/rest/v1/rpc/wasel_issue_profile_claim_invite`,
      {
        method: "POST",
        headers: rpcHeaders,
        body: JSON.stringify({
          p_actor_auth_user_id: authUser.id,
          p_app_user_id: body.appUserId,
          p_token_hash: tokenHash,
          p_expires_at: expiresAt,
        }),
      },
    );
  } catch {
    return jsonResponse({ error: "invite_service_unavailable" }, 503);
  }
  if (!rpcResponse.ok) return jsonResponse({ error: "invite_not_issued" }, 403);

  const result = await rpcResponse.json().catch(() => null) as
    | { app_user_id?: unknown; email?: unknown; expires_at?: unknown }
    | null;
  if (!result || result.app_user_id !== body.appUserId ||
      typeof result.email !== "string" || typeof result.expires_at !== "string") {
    return jsonResponse({ error: "invite_not_issued" }, 502);
  }

  // The token is returned only once to the authenticated admin; it is never logged.
  return jsonResponse({
    issued: true,
    appUserId: result.app_user_id,
    email: result.email,
    expiresAt: result.expires_at,
    inviteToken,
  }, 201);
});
