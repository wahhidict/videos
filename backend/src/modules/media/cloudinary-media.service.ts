import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';
import { createHash, randomUUID, timingSafeEqual } from 'node:crypto';

const MAX_IMAGE_BYTES = 8 * 1024 * 1024;
const ALLOWED_TYPES: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};
const ALLOWED_FORMATS = new Set(['jpg', 'jpeg', 'png', 'webp']);

@Injectable()
export class CloudinaryMediaService {
  private config() {
    const cloudName = process.env.CLOUDINARY_CLOUD_NAME?.trim();
    const apiKey = process.env.CLOUDINARY_API_KEY?.trim();
    const apiSecret = process.env.CLOUDINARY_API_SECRET?.trim();
    const assetFolder =
      process.env.CLOUDINARY_ASSET_FOLDER?.trim() || 'wasel/products';

    if (!cloudName || !apiKey || !apiSecret) {
      throw new ServiceUnavailableException(
        'خدمة الصور غير مهيأة على الخادم. أضف إعدادات Cloudinary أولاً.',
      );
    }
    if (
      !/^[a-zA-Z0-9_-]+$/.test(cloudName) ||
      !/^[a-zA-Z0-9_-]+$/.test(apiKey) ||
      !/^[a-zA-Z0-9/_-]+$/.test(assetFolder) ||
      assetFolder.includes('..') ||
      assetFolder.startsWith('/') ||
      assetFolder.endsWith('/')
    ) {
      throw new ServiceUnavailableException(
        'إعدادات Cloudinary على الخادم غير صالحة.',
      );
    }
    return { cloudName, apiKey, apiSecret, assetFolder };
  }

  private sign(params: Record<string, string>, apiSecret: string): string {
    const serialized = Object.keys(params)
      .sort()
      .map((key) => `${key}=${params[key]}`)
      .join('&');
    return createHash('sha1')
      .update(`${serialized}${apiSecret}`)
      .digest('hex');
  }

  async createProductUpload(
    restaurantId: string,
    productId: string,
    contentType: string,
    size: number,
  ) {
    if (!ALLOWED_TYPES[contentType]) {
      throw new BadRequestException(
        'صيغة الصورة غير مدعومة. استخدم JPG أو PNG أو WebP.',
      );
    }
    if (!Number.isInteger(size) || size < 1 || size > MAX_IMAGE_BYTES) {
      throw new BadRequestException('حجم الصورة يجب ألا يتجاوز 8 ميغابايت.');
    }

    const config = this.config();
    const timestamp = Math.floor(Date.now() / 1000);
    const publicId = `wasel_${restaurantId}_${productId}_${randomUUID()}`;
    const params = {
      asset_folder: config.assetFolder,
      public_id: publicId,
      timestamp: String(timestamp),
    };
    const signature = this.sign(params, config.apiSecret);

    return {
      uploadUrl: `https://api.cloudinary.com/v1_1/${config.cloudName}/image/upload`,
      apiKey: config.apiKey,
      timestamp,
      publicId,
      assetFolder: config.assetFolder,
      signature,
      expiresIn: 3600,
    };
  }

  async confirmProductUpload(
    publicId: string,
    version: number,
    responseSignature: string,
    restaurantId: string,
    productId: string,
  ) {
    const config = this.config();
    const prefix = `wasel_${restaurantId}_${productId}_`;
    const uuid = publicId.startsWith(prefix)
      ? publicId.slice(prefix.length)
      : '';
    if (
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
        uuid,
      )
    ) {
      throw new BadRequestException('معرّف الصورة غير صالح لهذا الصنف.');
    }
    if (!Number.isSafeInteger(version) || version < 1) {
      throw new BadRequestException('إصدار الصورة غير صالح.');
    }
    if (!/^[0-9a-f]{40}$/i.test(responseSignature)) {
      throw new BadRequestException('توقيع الصورة غير صالح.');
    }

    const expectedSignature = createHash('sha1')
      .update(`public_id=${publicId}&version=${version}${config.apiSecret}`)
      .digest();
    const receivedSignature = Buffer.from(responseSignature, 'hex');
    if (
      receivedSignature.length !== expectedSignature.length ||
      !timingSafeEqual(receivedSignature, expectedSignature)
    ) {
      throw new BadRequestException(
        'تعذر التحقق من توقيع الصورة الصادر عن Cloudinary.',
      );
    }

    const endpoint =
      `https://api.cloudinary.com/v1_1/${config.cloudName}/resources/image/upload/${encodeURIComponent(publicId)}`;
    const authorization = Buffer.from(
      `${config.apiKey}:${config.apiSecret}`,
    ).toString('base64');

    let response: Response;
    try {
      response = await fetch(endpoint, {
        method: 'GET',
        headers: {
          Accept: 'application/json',
          Authorization: `Basic ${authorization}`,
        },
      });
    } catch {
      throw new ServiceUnavailableException(
        'تعذر التحقق من الصورة لدى Cloudinary. حاول مجدداً.',
      );
    }
    if (response.status === 404) {
      throw new BadRequestException(
        'لم نعثر على الصورة في Cloudinary. أعد رفعها.',
      );
    }
    if (response.status === 401 || response.status === 403) {
      throw new ServiceUnavailableException(
        'مفتاح Cloudinary لا يملك صلاحية قراءة مجلد الصور. راجع دور المفتاح وصلاحيات مجلد wasel/products.',
      );
    }
    if (!response.ok) {
      throw new ServiceUnavailableException(
        'تعذر التحقق من الصورة لدى Cloudinary حالياً.',
      );
    }

    let resource: Record<string, unknown>;
    try {
      resource = (await response.json()) as Record<string, unknown>;
    } catch {
      throw new ServiceUnavailableException(
        'وصل رد غير صالح من Cloudinary أثناء التحقق من الصورة.',
      );
    }

    const format = String(resource.format ?? '').toLowerCase();
    const bytes = Number(resource.bytes);
    const imageUrl = String(resource.secure_url ?? '');
    if (
      resource.public_id !== publicId ||
      resource.resource_type !== 'image' ||
      !ALLOWED_FORMATS.has(format) ||
      !Number.isInteger(bytes) ||
      bytes < 1 ||
      bytes > MAX_IMAGE_BYTES ||
      !imageUrl.startsWith(
        `https://res.cloudinary.com/${config.cloudName}/`,
      )
    ) {
      throw new BadRequestException(
        'ملف الصورة المرفوع غير صالح أو حجمه أكبر من المسموح.',
      );
    }

    return {
      imageUrl,
      publicId,
      contentType: format === 'jpg' || format === 'jpeg'
        ? 'image/jpeg'
        : `image/${format}`,
      size: bytes,
    };
  }
}
