import { Injectable, ServiceUnavailableException } from '@nestjs/common';

export class IntegrationNotConfiguredException extends ServiceUnavailableException {
  constructor(integrationName: string, missingVars: string[]) {
    super({
      errorCode: 'INTEGRATION_NOT_CONFIGURED',
      integration: integrationName,
      missingEnvVars: missingVars,
      message: `الخدمة الخارجية (${integrationName}) غير مهيأة بعد: المتغيرات المطلوبة (${missingVars.join(', ')}) غير موجودة.`,
    });
  }
}

export interface MapsAdapter {
  calculateDistanceMeters(
    from: { lat: number; lng: number },
    to: { lat: number; lng: number },
  ): Promise<number>;
}

export interface OtpAdapter {
  sendVerificationCode(phone: string, code: string): Promise<{ providerMessageId: string }>;
}

export interface PushNotificationAdapter {
  sendPush(token: string, title: string, body: string): Promise<void>;
}

@Injectable()
export class EnvDrivenMapsAdapter implements MapsAdapter {
  async calculateDistanceMeters(
    from: { lat: number; lng: number },
    to: { lat: number; lng: number },
  ): Promise<number> {
    const provider = process.env.MAPS_PROVIDER;
    const apiKey = process.env.MAPS_API_KEY;
    if (!provider || !apiKey) {
      throw new IntegrationNotConfiguredException('Maps / Routing', ['MAPS_PROVIDER', 'MAPS_API_KEY']);
    }

    // Real HTTP integration endpoint hook (Google Distance Matrix / Mapbox / OSRM)
    if (provider.toUpperCase() === 'GOOGLE') {
      const url = `https://maps.googleapis.com/maps/api/distancematrix/json?origins=${from.lat},${from.lng}&destinations=${to.lat},${to.lng}&key=${encodeURIComponent(apiKey)}`;
      const res = await fetch(url);
      if (!res.ok) {
        throw new ServiceUnavailableException('تعذر الاتصال بمزود الخرائط الخارجي.');
      }
      const data: any = await res.json();
      const distance = data?.rows?.[0]?.elements?.[0]?.distance?.value;
      if (typeof distance !== 'number') {
        throw new ServiceUnavailableException('استجابة مزود الخرائط لا تحتوي على مسافة صالحة.');
      }
      return distance;
    }

    throw new IntegrationNotConfiguredException(`Maps Provider (${provider})`, ['MAPS_API_KEY']);
  }
}

@Injectable()
export class EnvDrivenOtpAdapter implements OtpAdapter {
  async sendVerificationCode(phone: string, code: string): Promise<{ providerMessageId: string }> {
    const provider = process.env.OTP_PROVIDER;
    const apiKey = process.env.OTP_API_KEY;
    if (!provider || !apiKey) {
      throw new IntegrationNotConfiguredException('SMS / OTP Gateway', ['OTP_PROVIDER', 'OTP_API_KEY']);
    }
    const endpoint = process.env.OTP_GATEWAY_URL;
    if (!endpoint) {
      throw new IntegrationNotConfiguredException('SMS / OTP Gateway', ['OTP_GATEWAY_URL']);
    }

    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({ to: phone, text: `رمز التحقق لمنصة واصل: ${code}` }),
    });
    if (!res.ok) {
      throw new ServiceUnavailableException('فشل إرسال رمز OTP عبر المزود الخارجي.');
    }
    const body: any = await res.json().catch(() => ({}));
    return { providerMessageId: String(body.messageId || body.id || 'SENT') };
  }
}

@Injectable()
export class EnvDrivenPushAdapter implements PushNotificationAdapter {
  async sendPush(token: string, title: string, body: string): Promise<void> {
    const fcmKey = process.env.FCM_SERVER_KEY;
    if (!fcmKey) {
      throw new IntegrationNotConfiguredException('Firebase Cloud Messaging (Push)', ['FCM_SERVER_KEY']);
    }

    const res = await fetch('https://fcm.googleapis.com/fcm/send', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `key=${fcmKey}`,
      },
      body: JSON.stringify({
        to: token,
        notification: { title, body },
      }),
    });
    if (!res.ok) {
      throw new ServiceUnavailableException('تعذر إرسال إشعار Push عبر FCM.');
    }
  }
}
