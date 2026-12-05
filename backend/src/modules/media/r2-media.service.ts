import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';
import {
  HeadObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { randomUUID } from 'node:crypto';

const MAX_IMAGE_BYTES = 8 * 1024 * 1024;
const ALLOWED_TYPES: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

@Injectable()
export class R2MediaService {
  private client: S3Client | null = null;

  private config() {
    const accountId = process.env.R2_ACCOUNT_ID;
    const accessKeyId = process.env.R2_ACCESS_KEY_ID;
    const secretAccessKey = process.env.R2_SECRET_ACCESS_KEY;
    const bucket = process.env.R2_BUCKET_NAME;
    const publicBaseUrl = process.env.R2_PUBLIC_BASE_URL?.replace(/\/+$/, '');
    if (!accountId || ! accessKeyId || !secretAccessKey || !bucket || !publicBaseUrl) {
      throw new ServiceUnavailableException(
        'خدمة الصور غير مهيأة على الخادم. أضف إعدادات Cloudflare R2 أولاً.',
      );
    }
    return { accountId, accessKeyId, secretAccessKey, bucket, publicBaseUrl };
  }

  private s3(): S3Client {
    if (this.client) return this.client;
    const config = this.config();
    this.client = new S3Client({
      region: 'auto',
      endpoint: `https://${config.accountId}.r2.cloudflarestorage.com`,
      credentials: {
        accessKeyId: config.accessKeyId,
        secretAccessKey: config.secretAccessKey,
      },
    });
    return this.client;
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
    const config = this.config();
    const key = `products/${restaurantId}/${productId}/${randomUUID()}.${extension}`;
    const uploadUrl = await getSignedUrl(
      this.s3(),
      new PutObjectCommand({
        Bucket: config.bucket,
        Key: key,
        ContentType: contentType,
      }),
      { expiresIn: 300 },
    );
    return {
      uploadUrl,
      key,
      publicUrl: `${config.publicBaseUrl}/${key}`,
      contentType,
      expiresIn: 300,
    };
  }

  async confirmProductUpload(key: string, restaurantId: string, productId: string) {
    const config = this.config();
    const prefix = `products/${restaurantId}/${productId}/`;
    if (!key.startsWith(prefix) || key.includes('..')) {
      throw new BadRequestException('مفتاح الصورة غير صالح لهذا الصنف.');
    }
    let head;
    try {
      head = await this.s3().send(
        new HeadObjectCommand({ Bucket: config.bucket, Key: key }),
      );
    } catch {
      throw new BadRequestException('لم نعثر على الصورة المرفوعة. أعد المحاولة.');
    }
    if (
      !head.ContentType ||
      !ALLOWED_TYPES[head.ContentType] ||
      !head.ContentLength ||
      head.ContentLength > MAX_IMAGE_BYTES
    ) {
      throw new BadRequestException('ملف الصورة المرفوع غير صالح أو حجمه أكبر من المسموح.');
    }
    const imageUrl = `${config.publicBaseUrl}/${key}`;
    return { imageUrl, contentType: head.ContentType, size: head.ContentLength };
  }
}
