import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  HttpStatus,
  Logger,
} from '@nestjs/common';
import { Request, Response } from 'express';

@Catch()
export class GlobalHttpExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger(GlobalHttpExceptionFilter.name);

  catch(exception: unknown, host: ArgumentsHost): void {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse<Response>();
    const request = ctx.getRequest<Request>();

    let status = HttpStatus.INTERNAL_SERVER_ERROR;
    let message: string | string[] = 'حدث خطأ داخلي غير متوقع في الخادم.';
    let errorCode = 'INTERNAL_ERROR';

    if (exception instanceof HttpException) {
      status = exception.getStatus();
      const body = exception.getResponse();
      if (typeof body === 'string') {
        message = body;
      } else if (typeof body === 'object' && body !== null) {
        const record = body as Record<string, any>;
        message = record.message || message;
        errorCode = record.errorCode || record.error || exception.name;
      }
    } else if (exception instanceof Error) {
      this.logger.error(
        `Unhandled error on ${request.method} ${request.url}: ${exception.message}`,
        exception.stack,
      );
      const databaseError = exception as Error & { code?: string; constraint?: string };
      if (databaseError.code === '23505') {
        status = HttpStatus.CONFLICT;
        errorCode = 'DUPLICATE_VALUE';
        if (databaseError.constraint?.includes('phone')) {
          message = 'رقم الهاتف مستخدم مسبقاً. جرّب تسجيل الدخول أو استخدم رقماً آخر.';
        } else if (databaseError.constraint?.includes('email')) {
          message = 'البريد الإلكتروني مستخدم مسبقاً. جرّب تسجيل الدخول أو استخدم بريداً آخر.';
        } else {
          message = 'هذه البيانات مسجلة مسبقاً. تحقق من رقم الهاتف والبريد الإلكتروني.';
        }
      } else if ((exception as any).code === '40001') {
        status = HttpStatus.CONFLICT;
        errorCode = 'SERIALIZATION_CONFLICT';
        message = 'تعارض في تنفيذ المعاملة المتزامنة، يرجى إعادة المحاولة.';
      }
    }

    response.status(status).json({
      success: false,
      statusCode: status,
      errorCode,
      message,
      path: request.url,
      timestamp: new Date().toISOString(),
    });
  }
}
