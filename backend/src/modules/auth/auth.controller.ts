import { Body, Controller, Get, Headers, Post, Req } from '@nestjs/common';
import { IsEmail, IsIn, IsNotEmpty, IsString, MinLength } from 'class-validator';
import { AuthenticatedPrincipal, Public } from '../../common/guards/jwt-rbac.guard';
import { AuthService } from './auth.service';

class BootstrapAdminDto {
  @IsString() @IsNotEmpty() fullName!: string;
  @IsEmail() email!: string;
  @IsString() @IsNotEmpty() phone!: string;
  @IsString() @MinLength(8) password!: string;
}

class RegisterDto {
  @IsString() @IsNotEmpty() fullName!: string;
  @IsEmail() email!: string;
  @IsString() @IsNotEmpty() phone!: string;
  @IsString() @MinLength(8) password!: string;
  @IsIn(['CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER'])
  role!: 'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER';
}

class LoginDto {
  @IsEmail() email!: string;
  @IsString() @IsNotEmpty() password!: string;
}

class RefreshDto {
  @IsString() @IsNotEmpty() refreshToken!: string;
}

class PasswordResetRequestDto {
  @IsString() @IsNotEmpty() phone!: string;
}

@Controller('auth')
export class AuthController {
  constructor(private readonly authService: AuthService) {}

  @Public()
  @Post('bootstrap-admin')
  bootstrapAdmin(
    @Body() body: BootstrapAdminDto,
    @Headers('x-bootstrap-admin-secret') bootstrapSecret?: string,
  ) {
    return this.authService.bootstrapSuperAdmin({ ...body, bootstrapSecret });
  }

  @Public()
  @Post('register')
  register(@Body() body: RegisterDto) {
    return this.authService.registerPublicUser(body);
  }

  @Public()
  @Post('login')
  login(@Body() body: LoginDto) {
    return this.authService.login(body);
  }

  @Public()
  @Post('refresh')
  refresh(@Body() body: RefreshDto) {
    return this.authService.refreshToken(body.refreshToken);
  }

  @Public()
  @Post('password-reset/request')
  requestPasswordReset(@Body() body: PasswordResetRequestDto) {
    return this.authService.requestPasswordReset(body.phone);
  }

  @Get('me')
  me(@Req() req: { user: AuthenticatedPrincipal }) {
    return req.user;
  }
}
