import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';

const MAX_IMAGE_BYTES = 8 * 1024 * 1024;
const BUCKET = 'wasel-menu-images';
const ALLOWED_TYPES: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

@Injectable()
export class SupabaseMediaService {
  private config() {
    const url = process.env.SUPABASE_URL?.trim().replace(/\/$/, '');
    const secret = process.env.SUPABASE_SECRET_KEY?.trim();
    if (!url || !secret) {
      throw new ServiceUnavailableException(
        'تخزين الصور عبر Supabase غير مهيأ على الخادم.',
      );
    }
    try {
      const parsed = new URL(url);
      if (parsed.protocol !== 'https:' && parsed.hostname !== 'localhost') {
        throw new Error('HTTPS required');
      }
    } catch {
      throw new ServiceUnavailableException('عنوان Supabase على الخادم غير صالح.');
    }
    return { url, secret };
  }

  private headers(secret: string) {
    // Modern sb_secret_* keys are API keys, not JWTs: send only via apikey.
    return { apikey: secret };
  }

  private objectUrl(url: string, bucket: string, path: string) {
    const encodedPath = path.split('/').map(encodeURIComponent).join('/');
    return `${url}/storage/v1/object/${bucket}/${encodedPath}`;
  }

  async createProductUpload(
    restaurantId: string,
    productId: string,
    contentType: string,
    size: number,
  ) {
    const extension = ALLOWED_TYPES[contentType];
    if (!extension) {
      throw new BadRequestException('صيغة الصورة غير مدعومة. استخدم JPG أو PNG أو WebP.');
    }
    if (!Number.isInteger(size) || size < 1 || size > MAX_IMAGE_BYTES) {
      throw new BadRequestException('حجم الصورة يجب ألا يتجاوز 8 ميغابايت.');
    }

    const { url, secret } = this.config();
    const storagePath = `products/${restaurantId}/${productId}/${randomUUID()}.${extension}`;
    const endpoint = `${url}/storage/v1/object/upload/sign/${BUCKET}/${storagePath.split('/').map(encodeURIComponent).join('/')}`;
    let response: Response;
    try {
      response = await fetch(endpoint, {
        method: 'POST',
        headers: { ...this.headers(secret), 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      });
    } catch {
      throw new ServiceUnavailableException('تعذر الاتصال بخدمة تخزين الصور Supabase.');
    }
    if (!response.ok) {
      throw new ServiceUnavailableException('تعذر إنشاء رابط رفع آمن في Supabase.');
    }
    const result = await response.json().catch(() => ({})) as Record<string, unknown>;
    const token = typeof result.token === 'string' ? result.token : '';
    if (!token) {
      throw new ServiceUnavailableException('لم يُرجع Supabase رمز رفع صالحاً.');
    }
    const uploadUrl = `${url}/storage/v1/object/upload/sign/${BUCKET}/${storagePath.split('/').map(encodeURIComponent).join('/')}?token=${encodeURIComponent(token)}`;
    return {
      bucket: BUCKET,
      storagePath,
      signedUploadUrl: uploadUrl,
      contentType,
      size,
      expiresIn: 7200,
    };
  }

  async confirmProductUpload(
    storagePath: string,
    restaurantId: string,
    productId: string,
    expectedContentType: string,
    expectedSize: number,
  ) {
    const prefix = `products/${restaurantId}/${productId}/`;
    const file = storagePath.startsWith(prefix) ? storagePath.slice(prefix.length) : '';
    if (!/^[0-9a-f-]{36}\.(jpg|png|webp)$/i.test(file)) {
      throw new BadRequestException('مسار الصورة غير صالح لهذا الصنف.');
    }
    if (!ALLOWED_TYPES[expectedContentType] ||
        !Number.isInteger(expectedSize) || expectedSize < 1 || expectedSize > MAX_IMAGE_BYTES) {
      throw new BadRequestException('بيانات الصورة غير صالحة.');
    }

    const { url, secret } = this.config();
    let response: Response;
    try {
      response = await fetch(this.objectUrl(url, 'authenticated', `${BUCKET}/${storagePath}`), {
        method: 'HEAD',
        headers: this.headers(secret),
      });
    } catch {
      throw new ServiceUnavailableException('تعذر التحقق من الصورة المرفوعة في Supabase.');
    }
    if (response.status === 404) {
      throw new BadRequestException('لم نعثر على الصورة المرفوعة. أعد المحاولة.');
    }
    if (!response.ok) {
      throw new ServiceUnavailableException('تعذر التحقق من ملف الصورة في Supabase.');
    }
    const contentType = response.headers.get('content-type')?.split(';')[0].trim().toLowerCase();
    const size = Number(response.headers.get('content-length'));
    if (contentType !== expectedContentType || size !== expectedSize ||
        !Number.isInteger(size) || size < 1 || size > MAX_IMAGE_BYTES) {
      throw new BadRequestException('نوع الصورة أو حجمها لا يطابق بيانات طلب الرفع.');
    }

    // Verify the actual file signature; do not trust a client-supplied MIME header.
    let sampleResponse: Response;
    try {
      sampleResponse = await fetch(this.objectUrl(url, 'authenticated', `${BUCKET}/${storagePath}`), {
        method: 'GET',
        headers: { ...this.headers(secret), Range: 'bytes=0-15' },
      });
    } catch {
      throw new ServiceUnavailableException('تعذر فحص محتوى الصورة في Supabase.');
    }
    if (!sampleResponse.ok) {
      throw new ServiceUnavailableException('تعذر فحص محتوى الصورة في Supabase.');
    }
    const sample = new Uint8Array(await sampleResponse.arrayBuffer());
    const ascii = (start: number, end: number) =>
      String.fromCharCode(...sample.slice(start, end));
    const validSignature = expectedContentType === 'image/jpeg'
      ? sample.length >= 3 && sample[0] === 0xff && sample[1] === 0xd8 && sample[2] === 0xff
      : expectedContentType === 'image/png'
        ? sample.length >= 8 && sample[0] === 0x89 && ascii(1, 4) === 'PNG' &&
          sample[4] === 0x0d && sample[5] === 0x0a && sample[6] === 0x1a && sample[7] === 0x0a
        : sample.length >= 12 && ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WEBP';
    if (!validSignature) {
      throw new BadRequestException('محتوى الملف لا يطابق صيغة الصورة المعلنة.');
    }
    return {
      imageUrl: `supabase://${BUCKET}/${storagePath}`,
      storagePath,
      bucket: BUCKET,
      contentType,
      size,
    };
  }

  async resolveImageUrl(imageUrl: string | null | undefined): Promise<string | null> {
    if (!imageUrl) return null;
    if (!imageUrl.startsWith('supabase://')) return imageUrl;
    const { url, secret } = this.config();
    const reference = imageUrl.slice('supabase://'.length);
    const slash = reference.indexOf('/');
    if (slash < 1) return null;
    const bucket = reference.slice(0, slash);
    const path = reference.slice(slash + 1);
    if (bucket !== BUCKET || !/^products\/[0-9a-f-]{36}\/[0-9a-f-]{36}\/[0-9a-f-]{36}\.(jpg|png|webp)$/i.test(path)) {
      return null;
    }
    const endpoint = `${url}/storage/v1/object/sign/${bucket}/${path.split('/').map(encodeURIComponent).join('/')}`;
    let response: Response;
    try {
      response = await fetch(endpoint, {
        method: 'POST',
        headers: { ...this.headers(secret), 'Content-Type': 'application/json' },
        body: JSON.stringify({ expiresIn: 3600 }),
      });
    } catch {
      throw new ServiceUnavailableException('تعذر إنشاء رابط قراءة مؤقت للصورة.');
    }
    if (!response.ok) {
      throw new ServiceUnavailableException('تعذر قراءة الصورة من Supabase.');
    }
    const result = await response.json().catch(() => ({})) as Record<string, unknown>;
    const signedURL = typeof result.signedURL === 'string' ? result.signedURL : '';
    if (!signedURL) throw new ServiceUnavailableException('لم يُرجع Supabase رابط قراءة صالحاً.');
    return signedURL.startsWith('http') ? signedURL : `${url}/storage/v1${signedURL.startsWith('/') ? '' : '/'}${signedURL}`;
  }

  async resolveProductImages(products: Array<Record<string, any>>) {
    return Promise.all(products.map(async (product) => {
      const images = Array.isArray(product.images) ? product.images : [];
      const resolved = await Promise.all(images.map(async (image: Record<string, any>) => ({
        ...image,
        image_url: await this.resolveImageUrl(image.image_url),
      })));
      return { ...product, images: resolved };
    }));
  }
}
