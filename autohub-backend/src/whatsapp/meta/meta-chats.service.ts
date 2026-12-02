import {
  BadRequestException,
  HttpException,
  HttpStatus,
  Injectable,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { IsNull, Not, Repository } from 'typeorm';
import {
  MessageDirection,
  MessageHistory,
  MessageStatus,
} from '../entities/message-history.entity';
import {
  WhatsAppConnection,
  WhatsAppConnectionStatus,
} from '../entities/whatsapp-connection.entity';
import { MetaWhatsAppConfig } from '../meta-whatsapp.config';
import {
  MetaWhatsAppApiError,
  MetaWhatsAppService,
} from '../meta-whatsapp.service';

/** metadata.channel для официального канала (Meta Cloud API). */
export const META_CHANNEL = 'meta';

const CUSTOMER_SERVICE_WINDOW_MS = 24 * 60 * 60 * 1000;

export function normalizeMetaPhone(input: string): string {
  let digits = (input ?? '').replace(/\D/g, '');
  if (digits.length === 11 && digits.startsWith('8'))
    digits = `7${digits.slice(1)}`;
  if (digits.length < 10 || digits.length > 15) {
    throw new BadRequestException('Некорректный номер телефона');
  }
  return digits;
}

/** Переводит ошибку Meta в понятный ответ для приложения. */
export function toHttpError(error: unknown): HttpException {
  if (error instanceof HttpException) return error;
  if (error instanceof MetaWhatsAppApiError) {
    switch (error.metaCode) {
      case 131047:
        return new HttpException(
          {
            error: 'outside_window',
            message:
              'Покупатель не писал больше 24 часов. Отправьте ему одобренный шаблон.',
          },
          HttpStatus.CONFLICT,
        );
      case 131030:
        return new HttpException(
          {
            error: 'recipient_not_allowed',
            message:
              'Приложение Meta в режиме разработки: добавьте этот номер в список тестовых получателей в Meta.',
          },
          HttpStatus.UNPROCESSABLE_ENTITY,
        );
      case 132001:
        return new HttpException(
          {
            error: 'template_not_found',
            message: 'Шаблон не найден или ещё не одобрен Meta.',
          },
          HttpStatus.UNPROCESSABLE_ENTITY,
        );
      default:
        return new HttpException(
          { error: 'meta_error', message: `Meta: ${error.message}` },
          error.statusCode && error.statusCode < 500
            ? HttpStatus.UNPROCESSABLE_ENTITY
            : HttpStatus.BAD_GATEWAY,
        );
    }
  }
  return new HttpException(
    'Не удалось выполнить запрос к WhatsApp',
    HttpStatus.BAD_GATEWAY,
  );
}

/**
 * Чаты и отправка через официальный WhatsApp Cloud API (номер, подключённый в Meta).
 * Магазин — только из JWT; номер и токен — из whatsapp_connections.
 */
@Injectable()
export class MetaChatsService {
  constructor(
    @InjectRepository(WhatsAppConnection)
    private readonly connections: Repository<WhatsAppConnection>,
    @InjectRepository(MessageHistory)
    private readonly history: Repository<MessageHistory>,
    private readonly meta: MetaWhatsAppService,
    private readonly metaConfig: MetaWhatsAppConfig,
  ) {}

  async getConnection(organizationId: string): Promise<WhatsAppConnection> {
    const connection = await this.connections.findOne({
      where: { organizationId, status: WhatsAppConnectionStatus.ACTIVE },
      order: { createdAt: 'DESC' },
    });
    if (!connection) {
      throw new BadRequestException(
        'WhatsApp (официальный API) не подключён. Подключите номер в разделе WhatsApp.',
      );
    }
    return connection;
  }

  /**
   * Тот же порядок, что у бота (WhatsAppInboundService): сначала токен из .env,
   * потому что строки подключений хранят его копию и устаревают при ротации.
   * Когда появятся токены клиентов из Embedded Signup, порядок поменяем вместе.
   */
  tokenFor(connection: { accessToken?: string | null }): string {
    return (
      this.metaConfig.fallbackAccessToken?.trim() ||
      connection.accessToken?.trim() ||
      ''
    );
  }

  async listChats(organizationId: string, limit = 50, offset = 0) {
    const rows: Array<{
      phone: string;
      name: string | null;
      message: string;
      direction: MessageDirection;
      sentAt: Date;
      lastInboundAt: Date | null;
    }> = await this.history.query(
      `
      SELECT DISTINCT ON (h."phone")
        h."phone",
        (SELECT x."metadata"->>'profileName' FROM "message_history" x
          WHERE x."organizationId" = h."organizationId" AND x."phone" = h."phone"
            AND x."whatsappConnectionId" IS NOT NULL
            AND x."metadata"->>'profileName' IS NOT NULL
          ORDER BY x."sentAt" DESC LIMIT 1) AS "name",
        (SELECT MAX(y."sentAt") FROM "message_history" y
          WHERE y."organizationId" = h."organizationId" AND y."phone" = h."phone"
            AND y."whatsappConnectionId" IS NOT NULL AND y."direction" = 'inbound') AS "lastInboundAt",
        h."message", h."direction", h."sentAt"
      FROM "message_history" h
      WHERE h."organizationId" = $1 AND h."whatsappConnectionId" IS NOT NULL
      ORDER BY h."phone", h."sentAt" DESC
      `,
      [organizationId],
    );
    const now = Date.now();
    return rows
      .map((r) => ({
        phone: r.phone,
        name: r.name,
        lastMessage: r.message,
        lastDirection: r.direction,
        lastAt: new Date(r.sentAt),
        windowOpen:
          r.lastInboundAt != null &&
          now - new Date(r.lastInboundAt).getTime() <
            CUSTOMER_SERVICE_WINDOW_MS,
      }))
      .sort((a, b) => b.lastAt.getTime() - a.lastAt.getTime())
      .slice(offset, offset + limit);
  }

  async chatMessages(organizationId: string, rawPhone: string, limit = 100) {
    const phone = normalizeMetaPhone(rawPhone);
    const items = await this.history.find({
      where: { organizationId, phone, whatsappConnectionId: Not(IsNull()) },
      order: { sentAt: 'DESC' },
      take: Math.min(Math.max(limit, 1), 200),
    });
    return items.reverse().map((m) => ({
      id: m.id,
      direction: m.direction,
      text: m.message,
      messageType: m.messageType,
      status: m.status,
      source:
        (m.metadata?.source as string | undefined) ??
        (m.direction === MessageDirection.INBOUND ? 'customer' : null),
      sentBy: m.sentBy,
      sentAt: m.sentAt,
      errorMessage: m.errorMessage,
    }));
  }

  /** Открыто ли 24-часовое окно: покупатель писал за последние сутки. */
  async isWindowOpen(organizationId: string, phone: string): Promise<boolean> {
    const last = await this.history.findOne({
      where: {
        organizationId,
        phone,
        direction: MessageDirection.INBOUND,
        whatsappConnectionId: Not(IsNull()),
      },
      order: { sentAt: 'DESC' },
    });
    return (
      !!last &&
      Date.now() - new Date(last.sentAt).getTime() < CUSTOMER_SERVICE_WINDOW_MS
    );
  }

  async sendText(
    organizationId: string,
    userId: string | null,
    rawPhone: string,
    text: string,
  ) {
    const phone = normalizeMetaPhone(rawPhone);
    const body = (text ?? '').trim();
    if (!body || body.length > 4096) {
      throw new BadRequestException('Текст пустой или длиннее 4096 символов');
    }
    const connection = await this.getConnection(organizationId);
    if (!(await this.isWindowOpen(organizationId, phone))) {
      throw toHttpError(
        new MetaWhatsAppApiError('outside window', 400, 131047),
      );
    }
    let messageId: string | undefined;
    try {
      ({ messageId } = await this.meta.sendTextMessage(
        connection.phoneNumberId,
        phone,
        body,
        this.tokenFor(connection),
      ));
    } catch (error) {
      throw toHttpError(error);
    }
    return this.saveOutbound(
      connection,
      phone,
      body,
      messageId,
      'manager',
      userId,
    );
  }

  /** Шаблон можно отправить в любое время, в том числе первым. */
  async sendTemplate(
    organizationId: string,
    userId: string | null,
    rawPhone: string,
    template: {
      name: string;
      language: string;
      params: string[];
      preview?: string;
    },
  ) {
    const phone = normalizeMetaPhone(rawPhone);
    const connection = await this.getConnection(organizationId);
    let messageId: string | undefined;
    try {
      ({ messageId } = await this.meta.sendTemplateMessage(
        connection.phoneNumberId,
        phone,
        {
          name: template.name,
          language: template.language,
          bodyParams: template.params,
        },
        this.tokenFor(connection),
      ));
    } catch (error) {
      throw toHttpError(error);
    }
    const text = template.preview?.trim() || `Шаблон «${template.name}»`;
    return this.saveOutbound(
      connection,
      phone,
      text,
      messageId,
      'manager',
      userId,
      {
        template: template.name,
        language: template.language,
      },
    );
  }

  /** Бот молчит, если менеджер недавно сам писал в этот чат из Vinly. */
  async isManagerActive(
    organizationId: string,
    phone: string,
    minutes: number,
  ): Promise<boolean> {
    if (minutes <= 0) return false;
    const since = new Date(Date.now() - minutes * 60_000);
    const count = await this.history
      .createQueryBuilder('h')
      .where('h.organizationId = :organizationId', { organizationId })
      .andWhere('h.phone = :phone', { phone })
      .andWhere('h.whatsappConnectionId IS NOT NULL')
      .andWhere('h.direction = :dir', { dir: MessageDirection.OUTBOUND })
      .andWhere(`h.metadata->>'source' = 'manager'`)
      .andWhere('h.sentAt > :since', { since })
      .getCount();
    return count > 0;
  }

  async saveOutbound(
    connection: { id: string; organizationId: string },
    phone: string,
    text: string,
    messageId: string | undefined | null,
    source: 'manager' | 'bot',
    userId: string | null,
    extra: Record<string, unknown> = {},
  ): Promise<MessageHistory> {
    return this.history.save(
      this.history.create({
        organizationId: connection.organizationId,
        whatsappConnectionId: connection.id,
        phone,
        externalMessageId: messageId ?? null,
        direction: MessageDirection.OUTBOUND,
        messageType: extra.template ? 'template' : 'text',
        message: text,
        metadata: { channel: META_CHANNEL, source, ...extra },
        status: MessageStatus.SENT,
        sentBy: userId,
        isBulk: false,
      }),
    );
  }
}
