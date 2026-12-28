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

function getServiceRoleKey(): string | null {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  return null;
}

function getPublishableKey(req: Request): string | null {
  const supplied = req.headers.get("apikey");
  if (supplied) return supplied;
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
  const serviceRoleKey = getServiceRoleKey();
  const publishableKey = getPublishableKey(req);
  if (!supabaseUrl || !serviceRoleKey || !publishableKey) {
    return jsonResponse({ error: "signup_service_not_configured" }, 503);
  }

  const length = Number(req.headers.get("content-length") ?? "0");
  if (Number.isFinite(length) && length > 8192) {
    return jsonResponse({ error: "request_too_large" }, 413);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, 400);
  }

  const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const password = typeof body.password === "string" ? body.password : "";
  const fullName = typeof body.fullName === "string" ? body.fullName.trim() : "";
  const phone = typeof body.phone === "string" ? body.phone.trim() : "";
  const role = typeof body.role === "string" ? body.role : "";
  const restaurantName = typeof body.restaurantName === "string" ? body.restaurantName.trim() : "";
  const restaurantAddress = typeof body.restaurantAddress === "string" ? body.restaurantAddress.trim() : "";

  if (!["CUSTOMER", "DRIVER", "RESTAURANT_OWNER"].includes(role)) {
    return jsonResponse({ error: "invalid_public_role" }, 400);
  }
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return jsonResponse({ error: "invalid_email" }, 400);
  }
  if (password.length < 8 || password.length > 128) {
    return jsonResponse({ error: "invalid_password_length" }, 400);
  }
  if (fullName.length < 2 || fullName.length > 120 || phone.length < 7 || phone.length > 32) {
    return jsonResponse({ error: "invalid_profile_fields" }, 400);
  }
  if (role === "RESTAURANT_OWNER" &&
      (restaurantName.length < 2 || restaurantName.length > 160 ||
       restaurantAddress.length < 5 || restaurantAddress.length > 400)) {
    return jsonResponse({ error: "restaurant_details_required" }, 400);
  }

  let response: Response;
  try {
    response = await fetch(`${supabaseUrl}/auth/v1/admin/users`, {
      method: "POST",
      headers: {
        "apikey": serviceRoleKey,
        "Authorization": `Bearer ${serviceRoleKey}`,
        "Content-Type": "application/json",
        "Accept": "application/json",
      },
      body: JSON.stringify({
        email,
        password,
        email_confirm: true,
        user_metadata: {
          full_name: fullName,
          phone,
          wasel_role: role,
          signup_channel: "public_test",
          ...(role === "RESTAURANT_OWNER"
            ? { restaurant_name: restaurantName, restaurant_address: restaurantAddress }
            : {}),
        },
      }),
    });
  } catch {
    return jsonResponse({ error: "auth_service_unavailable" }, 503);
  }

  const result = await response.json().catch(() => null) as
    | { id?: unknown; email?: unknown; msg?: unknown; message?: unknown; code?: unknown }
    | null;

  if (!response.ok) {
    const raw = String(result?.msg ?? result?.message ?? result?.code ?? "");
    if (response.status === 422 || /already|registered|duplicate|exists/i.test(raw)) {
      return jsonResponse({ error: "email_or_phone_already_registered" }, 409);
    }
    return jsonResponse({ error: "account_creation_failed" }, response.status >= 500 ? 503 : 400);
  }

  if (!result || typeof result.id !== "string") {
    return jsonResponse({ error: "account_creation_failed" }, 502);
  }

  return jsonResponse({
    created: true,
    userId: result.id,
    role,
    emailConfirmed: true,
  }, 201);
});
