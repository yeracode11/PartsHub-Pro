import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Post,
  Query,
  UseGuards,
  UsePipes,
  ValidationPipe,
} from '@nestjs/common';
import { JwtAuthGuard } from '../../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../../auth/guards/roles.guard';
import { Roles } from '../../auth/decorators/roles.decorator';
import { CurrentUser } from '../../auth/decorators/current-user.decorator';
import { UserRole } from '../../common/enums/user-role.enum';
import { MetaChatsService } from './meta-chats.service';
import { MetaTemplatesService } from './meta-templates.service';
import {
  CreateMetaTemplateDto,
  SendMetaTemplateDto,
  SendMetaTextDto,
} from './meta.dto';

type JwtUser = { id: string; organizationId: string };

/**
 * Официальный WhatsApp Cloud API: чаты, отправка и шаблоны.
 * Магазин — только из JWT.
 */
@Controller('api/whatsapp/meta')
@UseGuards(JwtAuthGuard, RolesGuard)
@UsePipes(new ValidationPipe({ whitelist: true, transform: true }))
export class MetaController {
  constructor(
    private readonly chats: MetaChatsService,
    private readonly templates: MetaTemplatesService,
  ) {}

  @Get('chats')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  listChats(
    @CurrentUser() user: JwtUser,
    @Query('limit') limit?: string,
    @Query('offset') offset?: string,
  ) {
    return this.chats.listChats(
      user.organizationId,
      Math.min(Number(limit) || 50, 200),
      Number(offset) || 0,
    );
  }

  @Get('chats/:phone/messages')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  messages(
    @CurrentUser() user: JwtUser,
    @Param('phone') phone: string,
    @Query('limit') limit?: string,
  ) {
    return this.chats.chatMessages(
      user.organizationId,
      phone,
      Number(limit) || 100,
    );
  }

  @Get('chats/:phone/window')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  async window(@CurrentUser() user: JwtUser, @Param('phone') phone: string) {
    const digits = phone.replace(/\D/g, '');
    return { open: await this.chats.isWindowOpen(user.organizationId, digits) };
  }

  @Post('chats/:phone/send')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  send(
    @CurrentUser() user: JwtUser,
    @Param('phone') phone: string,
    @Body() body: SendMetaTextDto,
  ) {
    return this.chats.sendText(
      user.organizationId,
      user.id ?? null,
      phone,
      body.text,
    );
  }

  @Post('chats/:phone/send-template')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  sendTemplate(
    @CurrentUser() user: JwtUser,
    @Param('phone') phone: string,
    @Body() body: SendMetaTemplateDto,
  ) {
    return this.chats.sendTemplate(
      user.organizationId,
      user.id ?? null,
      phone,
      {
        name: body.name,
        language: body.language,
        params: body.params ?? [],
        preview: body.preview,
      },
    );
  }

  @Get('templates')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  listTemplates(@CurrentUser() user: JwtUser) {
    return this.templates.list(user.organizationId);
  }

  @Post('templates')
  @Roles(UserRole.OWNER, UserRole.MANAGER)
  createTemplate(
    @CurrentUser() user: JwtUser,
    @Body() body: CreateMetaTemplateDto,
  ) {
    return this.templates.create(user.organizationId, body);
  }

  @Delete('templates/:name')
  @Roles(UserRole.OWNER)
  deleteTemplate(@CurrentUser() user: JwtUser, @Param('name') name: string) {
    return this.templates.remove(user.organizationId, name);
  }
}
