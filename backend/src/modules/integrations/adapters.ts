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
  getDrivingRoute(
    from: { lat: number; lng: number },
    to: { lat: number; lng: number },
  ): Promise<{ distanceMeters: number; durationSeconds: number; coordinates: number[][] }>;
}

export interface OtpAdapter {
  sendVerificationCode(phone: string, code: string): Promise<{ providerMessageId: string }>;
}

export interface PushNotificationAdapter {
  sendPush(token: string, title: string, body: string): Promise<void>;
}

@Injectable()
export class EnvDrivenMapsAdapter implements MapsAdapter {
  private routingUrl() {
    const base = process.env.ROUTING_BASE_URL?.trim().replace(/\/$/, '');
    if (!base) {
      throw new IntegrationNotConfiguredException('OSRM-compatible routing', ['ROUTING_BASE_URL']);
    }
    try {
      const parsed = new URL(base);
      if (parsed.protocol !== 'https:' && parsed.hostname !== 'localhost') {
        throw new Error('HTTPS required');
      }
    } catch {
      throw new ServiceUnavailableException('عنوان خدمة المسارات غير صالح.');
    }
    return base;
  }

  async getDrivingRoute(
    from: { lat: number; lng: number },
    to: { lat: number; lng: number },
  ) {
    const base = this.routingUrl();
    const coordinates = `${from.lng},${from.lat};${to.lng},${to.lat}`;
    let response: Response;
    try {
      response = await fetch(
        `${base}/route/v1/driving/${coordinates}?overview=full&geometries=geojson&steps=false`,
        { headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(10000) },
      );
    } catch {
      throw new ServiceUnavailableException('تعذر الاتصال بخدمة حساب المسارات.');
    }
    if (!response.ok) {
      throw new ServiceUnavailableException('فشلت خدمة حساب المسار.');
    }
    const data = await response.json().catch(() => null) as any;
    const route = data?.code === 'Ok' && Array.isArray(data?.routes) ? data.routes[0] : null;
    const points = route?.geometry?.coordinates;
    if (!route || !Array.isArray(points) ||
        typeof route.distance !== 'number' || typeof route.duration !== 'number' ||
        points.some((point: unknown) => !Array.isArray(point) || point.length < 2 ||
          typeof point[0] !== 'number' || typeof point[1] !== 'number')) {
      throw new ServiceUnavailableException('لم تُرجع خدمة المسارات طريقاً صالحاً.');
    }
    return {
      distanceMeters: Math.round(route.distance),
      durationSeconds: Math.round(route.duration),
      coordinates: points as number[][],
    };
  }

  async calculateDistanceMeters(
    from: { lat: number; lng: number },
    to: { lat: number; lng: number },
  ): Promise<number> {
    return (await this.getDrivingRoute(from, to)).distanceMeters;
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
