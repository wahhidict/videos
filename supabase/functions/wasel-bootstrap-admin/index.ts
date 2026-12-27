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

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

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

  let body: { bootstrapToken?: unknown };
  try {
    body = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, 400);
  }
  if (!body || typeof body.bootstrapToken !== "string" ||
      !/^[0-9a-f]{64}$/i.test(body.bootstrapToken)) {
    return jsonResponse({ error: "invalid_bootstrap_token" }, 400);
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

  const authUser = await authResponse.json().catch(() => null) as
    | { id?: unknown; email_confirmed_at?: unknown }
    | null;
  if (!authUser || typeof authUser.id !== "string" ||
      typeof authUser.email_confirmed_at !== "string") {
    return jsonResponse({ error: "verified_email_required" }, 403);
  }

  let rpcResponse: Response;
  try {
    rpcResponse = await fetch(`${supabaseUrl}/rest/v1/rpc/wasel_claim_first_super_admin`, {
      method: "POST",
      headers: {
        "apikey": publishableKey,
        "Authorization": `Bearer ${bearer}`,
        "Content-Type": "application/json",
        "Accept": "application/json",
      },
      body: JSON.stringify({ p_bootstrap_token: body.bootstrapToken }),
    });
  } catch {
    return jsonResponse({ error: "bootstrap_service_unavailable" }, 503);
  }

  if (!rpcResponse.ok) {
    return jsonResponse({ error: "bootstrap_not_accepted" },
      rpcResponse.status === 401 ? 401 : 403);
  }

  const result = await rpcResponse.json().catch(() => null);
  if (!result || result.claimed !== true ||
      !Array.isArray(result.roles) || !result.roles.includes("SUPER_ADMIN")) {
    return jsonResponse({ error: "bootstrap_not_accepted" }, 403);
  }

  return jsonResponse({
    claimed: true,
    appUserId: result.app_user_id,
    roles: result.roles,
  });
});
