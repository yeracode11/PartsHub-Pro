import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { WhatsAppController } from './whatsapp.controller';
import { WhatsAppWebhookController } from './whatsapp-webhook.controller';
import { WhatsAppMetaWebhookController } from './whatsapp-meta-webhook.controller';
import { WhatsAppConnectionController } from './whatsapp-connection.controller';
import { WhatsAppService } from './whatsapp.service';
import { TemplatesController } from './templates.controller';
import { TemplatesService } from './templates.service';
import { MessageHistoryController } from './message-history.controller';
import { MessageHistoryService } from './message-history.service';
import { MessageTemplate } from './entities/message-template.entity';
import { MessageHistory } from './entities/message-history.entity';
import { WhatsAppConnection } from './entities/whatsapp-connection.entity';
import { WhatsAppMetaRecipientCache } from './entities/whatsapp-meta-recipient-cache.entity';
import { WhatsAppMetaRecipientCacheService } from './whatsapp-meta-recipient-cache.service';
import { VehiclesModule } from '../vehicles/vehicles.module';
import { MetaWhatsAppConfig } from './meta-whatsapp.config';
import { MetaWhatsAppService } from './meta-whatsapp.service';
import { WhatsAppConnectionService } from './whatsapp-connection.service';
import { WhatsAppTenantResolver } from './whatsapp-tenant-resolver.service';
import { WhatsAppInboundService } from './whatsapp-inbound.service';
import { QwenModule } from '../ai/qwen.module';
import { InventoryModule } from '../inventory/inventory.module';
import { PhoneVerificationModule } from '../phone-verification/phone-verification.module';
import { WhatsAppWebInstance } from './web/whatsapp-web-instance.entity';
import { WaGatewayConfig } from './web/wa-gateway.config';
import { WaGatewayClient } from './web/wa-gateway.client';
import { WhatsAppWebService } from './web/whatsapp-web.service';
import { WhatsAppWebController } from './web/whatsapp-web.controller';
import { WaGatewayWebhookController } from './web/wa-gateway-webhook.controller';
import { MetaChatsService } from './meta/meta-chats.service';
import { MetaTemplatesService } from './meta/meta-templates.service';
import { MetaController } from './meta/meta.controller';

@Module({
  imports: [
    TypeOrmModule.forFeature([
      MessageTemplate,
      MessageHistory,
      WhatsAppConnection,
      WhatsAppMetaRecipientCache,
      WhatsAppWebInstance,
    ]),
    VehiclesModule,
    QwenModule,
    InventoryModule,
    PhoneVerificationModule,
  ],
  controllers: [
    WhatsAppController,
    WhatsAppWebhookController,
    WhatsAppMetaWebhookController,
    WhatsAppConnectionController,
    TemplatesController,
    MessageHistoryController,
    WhatsAppWebController,
    WaGatewayWebhookController,
    MetaController,
  ],
  providers: [
    WhatsAppService,
    TemplatesService,
    MessageHistoryService,
    MetaWhatsAppConfig,
    MetaWhatsAppService,
    WhatsAppConnectionService,
    WhatsAppTenantResolver,
    WhatsAppInboundService,
    WhatsAppMetaRecipientCacheService,
    WaGatewayConfig,
    WaGatewayClient,
    WhatsAppWebService,
    MetaChatsService,
    MetaTemplatesService,
  ],
  exports: [
    WhatsAppService,
    TemplatesService,
    MessageHistoryService,
    MetaWhatsAppService,
    WhatsAppConnectionService,
    WhatsAppTenantResolver,
    WhatsAppInboundService,
    WhatsAppWebService,
  ],
})
export class WhatsAppModule {}
