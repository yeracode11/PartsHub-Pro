import { Injectable, Logger } from '@nestjs/common';
import { MetaWebhookPayload } from './dto/meta-webhook.types';
import { parseMetaInboundEvents } from './meta-webhook.parser';
import { WhatsAppTenantResolver } from './whatsapp-tenant-resolver.service';
import { MessageHistoryService } from './message-history.service';
import { MetaWhatsAppService } from './meta-whatsapp.service';
import { MetaWhatsAppConfig } from './meta-whatsapp.config';
import { QwenService } from '../ai/qwen.service';
import { QwenIntentResult } from '../ai/qwen-intent.types';
import { StockService } from '../inventory/stock.service';
import { PhoneVerificationService } from '../phone-verification/phone-verification.service';
import { META_CHANNEL, MetaChatsService } from './meta/meta-chats.service';
import { WaGatewayConfig } from './web/wa-gateway.config';
import {
  formatGreeting,
  formatHandoff,
  formatParserUnavailable,
} from '../inventory/stock-response.formatter';

/** Намерения, на которые отвечаем проверкой каталога. */
const CATALOG_INTENTS: ReadonlySet<string> = new Set([
  'check_stock',
  'check_price',
  'search_part',
]);

@Injectable()
export class WhatsAppInboundService {
  private readonly logger = new Logger(WhatsAppInboundService.name);

  constructor(
    private readonly tenantResolver: WhatsAppTenantResolver,
    private readonly messageHistoryService: MessageHistoryService,
    private readonly metaWhatsAppService: MetaWhatsAppService,
    private readonly metaConfig: MetaWhatsAppConfig,
    private readonly qwenService: QwenService,
    private readonly stockService: StockService,
    private readonly phoneVerification: PhoneVerificationService,
    private readonly metaChats: MetaChatsService,
    private readonly botConfig: WaGatewayConfig,
  ) {}

  /**
   * Обработка Meta webhook. Всегда завершается без throw (controller → HTTP 200).
   */
  async handleWebhookPayload(body: MetaWebhookPayload): Promise<void> {
    this.logger.log('META INBOUND SERVICE CALLED');

    const events = parseMetaInboundEvents(body);
    if (events.length === 0) {
      this.logger.log(
        `META INBOUND: no message events parsed object=${body?.object ?? 'n/a'} entries=${body?.entry?.length ?? 0}`,
      );
      return;
    }

    for (const event of events) {
      this.logger.log(
        `META INBOUND phone_number_id=${event.phoneNumberId} messageId=${event.messageId}`,
      );
      try {
        await this.processInboundEvent(event);
      } catch (error) {
        this.logger.error(
          `META INBOUND event failed messageId=${event.messageId}: ${
            error instanceof Error ? error.stack : String(error)
          }`,
        );
      }
    }
  }

  private async processInboundEvent(event: {
    phoneNumberId: string;
    wabaId?: string;
    messageId: string;
    from: string;
    recipientWaId: string;
    type: string;
    textBody?: string;
    profileName?: string;
  }): Promise<void> {
    const existing = await this.messageHistoryService.findByExternalMessageId(
      event.messageId,
    );
    if (existing) {
      this.logger.log(
        `META MESSAGE duplicate skipped messageId=${event.messageId}`,
      );
      return;
    }

    const tenant = await this.tenantResolver.resolveByPhoneNumberId(
      event.phoneNumberId,
    );

    if (event.type === 'text' && event.textBody) {
      const handled = await this.tryHandlePhoneVerification(event, tenant);
      if (handled) return;
    }

    if (!tenant) {
      this.logger.warn(
        `Unknown Meta phone_number_id=${event.phoneNumberId} messageId=${event.messageId}`,
      );
      return;
    }

    this.logger.log(
      `META TENANT RESOLVED organizationId=${tenant.organizationId} phone_number_id=${event.phoneNumberId}`,
    );

    const baseInbound = {
      organizationId: tenant.organizationId,
      whatsappConnectionId: tenant.connection.id,
      phone: event.from,
      externalMessageId: event.messageId,
      metadata: {
        wabaId: event.wabaId,
        channel: META_CHANNEL,
        source: 'customer',
        profileName: event.profileName ?? null,
      },
    };

    if (event.type !== 'text') {
      const saved = await this.messageHistoryService.createInbound({
        ...baseInbound,
        messageType: event.type,
        message: `[${event.type}]`,
        metadata: { ...baseInbound.metadata, unsupportedType: true },
      });
      if (saved?.created) {
        this.logger.log(
          `META MESSAGE SAVED messageId=${event.messageId} type=${event.type}`,
        );
      }
      return;
    }

    const text = event.textBody?.trim() ?? '';
    const saved = await this.messageHistoryService.createInbound({
      ...baseInbound,
      messageType: 'text',
      message: text,
    });

    if (!saved) {
      return;
    }

    if (!saved.created) {
      this.logger.log(
        `META MESSAGE duplicate skipped messageId=${event.messageId}`,
      );
      return;
    }

    this.logger.log(`META MESSAGE SAVED messageId=${event.messageId}`);

    // Менеджер недавно отвечал из Vinly — бот не вмешивается в разговор.
    const managerActive = await this.metaChats
      .isManagerActive(
        tenant.organizationId,
        event.from,
        this.botConfig.botPauseAfterManagerMinutes,
      )
      .catch(() => false);
    if (managerActive) {
      this.logger.log(
        `[BOT] skipped: manager active organizationId=${tenant.organizationId}`,
      );
      return;
    }

    const intent = await this.resolveQwenIntent(text, tenant.organizationId);
    const replyText = await this.buildOutboundReply(
      tenant.organizationId,
      text,
      intent,
    );

    const outboundId = await this.sendWhatsAppText(
      tenant.connection,
      event.phoneNumberId,
      event.recipientWaId,
      replyText,
      event.messageId,
      intent && CATALOG_INTENTS.has(intent.intent) ? 'stock' : 'echo',
    );

    // Ответ бота виден в чате магазина рядом с вопросом покупателя.
    if (outboundId !== null && tenant.connection.id) {
      await this.metaChats
        .saveOutbound(
          { id: tenant.connection.id, organizationId: tenant.organizationId },
          event.from,
          replyText,
          outboundId,
          'bot',
          null,
        )
        .catch((error: unknown) =>
          this.logger.warn(
            `[BOT] reply not saved to history: ${error instanceof Error ? error.message : String(error)}`,
          ),
        );
    }
  }

  /**
   * Код подтверждения номера Vinly. Ответ в окне 24ч после входящего —
   * бесплатный сервисный, шаблон Meta не нужен.
   */
  private async tryHandlePhoneVerification(
    event: {
      phoneNumberId: string;
      messageId: string;
      from: string;
      recipientWaId: string;
      textBody?: string;
    },
    tenant: { connection: { accessToken: string } } | null,
  ): Promise<boolean> {
    let reply: string | null;
    try {
      reply = await this.phoneVerification.handleInboundMessage({
        from: event.from,
        text: event.textBody ?? '',
        messageId: event.messageId,
      });
    } catch (error) {
      this.logger.error(
        `[VERIFY] inbound failed messageId=${event.messageId}: ${
          error instanceof Error ? error.message : String(error)
        }`,
      );
      return false;
    }
    if (!reply) return false;

    await this.sendWhatsAppText(
      tenant?.connection ?? { accessToken: '' },
      event.phoneNumberId,
      event.recipientWaId,
      reply,
      event.messageId,
      'verify',
    );
    return true;
  }

  /**
   * Ответ бота на текст покупателя для любого канала (официальный API или QR-шлюз).
   * Никогда не бросает: при сбое Qwen вернёт вежливое «не понял».
   */
  async generateBotReply(
    organizationId: string,
    text: string,
  ): Promise<string> {
    const intent = await this.resolveQwenIntent(text, organizationId);
    return this.buildOutboundReply(organizationId, text, intent);
  }

  private async resolveQwenIntent(
    messageText: string,
    organizationId: string,
  ): Promise<QwenIntentResult | null> {
    try {
      const intent = await this.qwenService.parseIntent(messageText);
      if (!intent) {
        this.logger.warn('[AI] intent unavailable or invalid');
        return null;
      }
      this.logSafeQwenIntent(organizationId, intent);
      return intent;
    } catch (error) {
      this.logger.error(
        `[AI] intent failed: ${
          error instanceof Error ? error.message : String(error)
        }`,
      );
      return null;
    }
  }

  private logSafeQwenIntent(
    organizationId: string,
    result: QwenIntentResult,
  ): void {
    const vehicle = [
      result.vehicle.brand,
      result.vehicle.model,
      result.vehicle.generation,
    ]
      .filter(Boolean)
      .join(' ');
    const part = result.part.name ?? 'n/a';
    const position = result.part.position ?? 'n/a';

    this.logger.log(
      `[AI] intent=${result.intent} organizationId=${organizationId} vehicle=${vehicle || 'n/a'} part=${part} position=${position}`,
    );
  }

  private async buildOutboundReply(
    organizationId: string,
    inboundText: string,
    intent: QwenIntentResult | null,
  ): Promise<string> {
    if (!intent) {
      return formatParserUnavailable(inboundText);
    }

    if (CATALOG_INTENTS.has(intent.intent)) {
      try {
        const stockReply = await this.stockService.buildCheckStockReply(
          organizationId,
          intent,
        );
        this.logger.log('[WHATSAPP] stock response prepared');
        return stockReply;
      } catch (error) {
        this.logger.error(
          `[STOCK] ${intent.intent} failed: ${
            error instanceof Error ? error.message : String(error)
          }`,
        );
        return formatParserUnavailable(inboundText);
      }
    }

    if (intent.intent === 'greeting') {
      return formatGreeting(intent.language);
    }

    // order_status, гарантия, происхождение двигателя, unknown: данных для ответа
    // у бота нет — ничего не выдумываем, передаём менеджеру.
    return formatHandoff(intent.language);
  }

  private async sendWhatsAppText(
    connection: { accessToken: string },
    phoneNumberId: string,
    recipientWaId: string,
    body: string,
    inboundMessageId: string,
    kind: 'echo' | 'stock' | 'verify',
  ): Promise<string | undefined | null> {
    const envToken = this.metaConfig.fallbackAccessToken?.trim();
    const connectionToken = connection.accessToken?.trim();
    const accessToken = envToken || connectionToken;
    const tokenSource = envToken
      ? 'env'
      : connectionToken
        ? 'connection'
        : 'none';

    if (!accessToken) {
      this.logger.error(
        `META outbound skipped: access token not configured inboundMessageId=${inboundMessageId}`,
      );
      return null;
    }

    this.logger.log(`META outbound token source=${tokenSource} kind=${kind}`);

    try {
      const result = await this.metaWhatsAppService.sendTextMessage(
        phoneNumberId,
        recipientWaId,
        body,
        accessToken,
      );
      if (kind === 'stock') {
        this.logger.log(
          `[WHATSAPP] stock response sent messageId=${inboundMessageId} outboundId=${result.messageId ?? 'n/a'}`,
        );
      } else {
        this.logger.log(
          `META ECHO SENT messageId=${inboundMessageId} outboundId=${result.messageId ?? 'n/a'}`,
        );
      }
      return result.messageId;
    } catch (error) {
      this.logger.error(
        `META outbound failed kind=${kind} inboundMessageId=${inboundMessageId}: ${
          error instanceof Error ? error.message : String(error)
        }`,
      );
      return null;
    }
  }
}
