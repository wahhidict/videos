import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import type { Database } from './database.types';

type ViteSupabaseEnv = {
  VITE_SUPABASE_URL?: string;
  VITE_SUPABASE_PUBLISHABLE_KEY?: string;
  VITE_WASEL_DATA_SOURCE?: string;
};

const env = (import.meta as unknown as { env?: ViteSupabaseEnv }).env ?? {};
const supabaseUrl = env.VITE_SUPABASE_URL?.trim() ?? '';
const publishableKey = env.VITE_SUPABASE_PUBLISHABLE_KEY?.trim() ?? '';

export const waselSupabaseConfigured =
  supabaseUrl.startsWith('https://') &&
  supabaseUrl.endsWith('.supabase.co') &&
  publishableKey.length > 0 &&
  !publishableKey.startsWith('sb_secret_');

// WASEL's browser client is Supabase-only. Missing public configuration fails closed;
// it must never silently fall back to the retired NestJS API.
export const waselSupabaseDataSourceEnabled = true;

export const waselSupabase: SupabaseClient<Database> | null = waselSupabaseConfigured
  ? createClient<Database>(supabaseUrl, publishableKey, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
      },
      realtime: {
        params: { eventsPerSecond: 10 },
      },
    })
  : null;

function requireClient(): SupabaseClient {
  if (!waselSupabase) {
    throw new Error(
      'Supabase is not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.',
    );
  }
  return waselSupabase;
}

export async function waselSupabaseSignIn(email: string, password: string) {
  const { data, error } = await requireClient().auth.signInWithPassword({
    email: email.trim().toLowerCase(),
    password,
  });
  if (error) throw error;
  return data;
}

/// Public test onboarding uses a server-side Auth Admin call so accounts
/// are confirmed without sending OTP or confirmation email. The Edge Function
/// enforces the non-privileged role allow-list and the database trigger assigns
/// server-managed app_metadata roles.
export async function waselSupabaseSignUpAccount(input: {
  email: string;
  password: string;
  fullName: string;
  phone: string;
  role: 'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER';
  restaurantName?: string;
  restaurantAddress?: string;
}) {
  const client = requireClient();
  const { data, error } = await client.functions.invoke('wasel-public-signup', {
    body: {
      email: input.email.trim().toLowerCase(),
      password: input.password,
      fullName: input.fullName.trim(),
      phone: input.phone.trim(),
      role: input.role,
      restaurantName: input.restaurantName?.trim(),
      restaurantAddress: input.restaurantAddress?.trim(),
    },
  });
  if (error) throw error;
  if (!data || data.created !== true) throw new Error('تعذر إنشاء حساب واصل.');
  const signedIn = await client.auth.signInWithPassword({
    email: input.email.trim().toLowerCase(),
    password: input.password,
  });
  if (signedIn.error) throw signedIn.error;
  return signedIn.data;
}

export async function waselSupabaseClaimFirstSuperAdmin(bootstrapToken: string) {
  const { data, error } = await requireClient().functions.invoke(
    'wasel-bootstrap-admin',
    { body: { bootstrapToken } },
  );
  if (error) throw error;
  return data as { claimed: true; appUserId: string; roles: string[] };
}

export async function waselSupabaseIssueProfileInvite(appUserId: string) {
  const { data, error } = await requireClient().functions.invoke(
    'wasel-issue-profile-invite',
    { body: { appUserId } },
  );
  if (error) throw error;
  return data as {
    issued: true;
    appUserId: string;
    email: string;
    expiresAt: string;
    inviteToken: string;
  };
}

export async function waselSupabaseClaimProfileInvite(inviteToken: string) {
  const { data, error } = await requireClient().rpc(
    'claim_preprovisioned_wasel_profile',
    { p_invite_token: inviteToken },
  );
  if (error) throw error;
  return data as { claimed: true; app_user_id: string; roles: string[] };
}

export async function waselSupabaseRpc<T = unknown>(
  functionName: string,
  params: Record<string, unknown> = {},
): Promise<T> {
  const { data, error } = await requireClient().rpc(functionName, params);
  if (error) throw error;
  return data as T;
}

export async function waselSupabaseUploadMenuImage(input: {
  restaurantId: string;
  productId: string;
  file: File;
}) {
  const client = requireClient();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('يجب تسجيل الدخول أولاً.');
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(input.file.type)) {
    throw new Error('صيغة الصورة غير مدعومة.');
  }
  if (input.file.size <= 0 || input.file.size > 8 * 1024 * 1024) {
    throw new Error('يجب ألا يتجاوز حجم الصورة 8 ميغابايت.');
  }

  const extension = input.file.type === 'image/jpeg'
    ? 'jpg'
    : input.file.type === 'image/png' ? 'png' : 'webp';
  const fileName = `${Date.now()}-${crypto.randomUUID()}.${extension}`;
  const path = `${input.restaurantId}/${input.productId}/${fileName}`;
  const { error } = await client.storage
    .from('wasel-menu-images')
    .upload(path, input.file, {
      contentType: input.file.type,
      upsert: false,
    });
  if (error) throw error;
  return path;
}

export async function waselSupabaseCreateMenuImageUrl(
  objectPath: string,
  expiresIn = 3600,
) {
  const { data, error } = await requireClient()
    .storage.from('wasel-menu-images')
    .createSignedUrl(objectPath, expiresIn);
  if (error) throw error;
  return data.signedUrl;
}

export function waselSupabaseSubscribeOrder(
  orderId: string,
  onChange: (payload: unknown) => void,
) {
  return requireClient()
    .channel(`wasel:order:${orderId}`, { config: { private: true } })
    .on(
      'postgres_changes',
      {
        event: '*',
        schema: 'public',
        table: 'orders',
        filter: `id=eq.${orderId}`,
      },
      onChange,
    )
    .subscribe();
}
