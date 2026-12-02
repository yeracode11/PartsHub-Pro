/* eslint-disable @typescript-eslint/no-unsafe-assignment, @typescript-eslint/no-unsafe-member-access, @typescript-eslint/no-unsafe-return, @typescript-eslint/no-unsafe-argument, @typescript-eslint/no-unsafe-call, @typescript-eslint/no-explicit-any, @typescript-eslint/require-await -- моки репозиториев в тестах */
import { HttpException } from '@nestjs/common';
import { MetaWhatsAppApiError } from '../meta-whatsapp.service';
import { MetaChatsService, toHttpError } from './meta-chats.service';
import {
  MetaTemplatesService,
  countPlaceholders,
} from './meta-templates.service';

const ORG = 'org-1';
const connection = {
  id: 'conn-1',
  organizationId: ORG,
  phoneNumberId: '1398564366663975',
  wabaId: '3483066548542535',
  accessToken: 'conn-token',
};

function makeChats(lastInboundAgoMs: number | null) {
  const saved: any[] = [];
  const connections = { findOne: jest.fn().mockResolvedValue(connection) };
  const history = {
    findOne: jest
      .fn()
      .mockResolvedValue(
        lastInboundAgoMs == null
          ? null
          : { sentAt: new Date(Date.now() - lastInboundAgoMs) },
      ),
    create: jest.fn().mockImplementation((r) => r),
    save: jest.fn().mockImplementation(async (r) => {
      saved.push(r);
      return r;
    }),
  };
  const meta = {
    sendTextMessage: jest.fn().mockResolvedValue({ messageId: 'wamid.out' }),
    sendTemplateMessage: jest
      .fn()
      .mockResolvedValue({ messageId: 'wamid.tpl' }),
    listTemplates: jest.fn().mockResolvedValue([]),
    createTemplate: jest
      .fn()
      .mockResolvedValue({ id: 't1', status: 'PENDING' }),
    deleteTemplate: jest.fn(),
  };
  const config = { fallbackAccessToken: '' };
  const service = new MetaChatsService(
    connections as any,
    history as any,
    meta as any,
    config as any,
  );
  return { service, meta, saved };
}

describe('MetaChatsService', () => {
  it('sends free-form text inside the 24h window and saves it as a manager message', async () => {
    const { service, meta, saved } = makeChats(60 * 60 * 1000);
    await service.sendText(
      ORG,
      'user-1',
      '+7 777 644 20 04',
      'Здравствуйте, бампер есть',
    );
    expect(meta.sendTextMessage).toHaveBeenCalledWith(
      connection.phoneNumberId,
      '77776442004',
      'Здравствуйте, бампер есть',
      'conn-token',
    );
    expect(saved[0]).toMatchObject({
      whatsappConnectionId: 'conn-1',
      direction: 'outbound',
      sentBy: 'user-1',
      externalMessageId: 'wamid.out',
      metadata: expect.objectContaining({ channel: 'meta', source: 'manager' }),
    });
  });

  it('refuses free-form text outside the window and asks for a template', async () => {
    const { service, meta } = makeChats(25 * 60 * 60 * 1000);
    await expect(
      service.sendText(ORG, null, '77776442004', 'привет'),
    ).rejects.toMatchObject({
      status: 409,
    });
    expect(meta.sendTextMessage).not.toHaveBeenCalled();
  });

  it('templates can be sent any time', async () => {
    const { service, meta, saved } = makeChats(null);
    await service.sendTemplate(ORG, 'user-1', '77776442004', {
      name: 'order_ready',
      language: 'ru',
      params: ['А-123'],
      preview: 'Заказ А-123 готов',
    });
    expect(meta.sendTemplateMessage).toHaveBeenCalledWith(
      connection.phoneNumberId,
      '77776442004',
      { name: 'order_ready', language: 'ru', bodyParams: ['А-123'] },
      'conn-token',
    );
    expect(saved[0]).toMatchObject({
      message: 'Заказ А-123 готов',
      messageType: 'template',
    });
  });

  it('maps Meta error codes to clear http errors', () => {
    expect(
      toHttpError(new MetaWhatsAppApiError('x', 400, 131047)).getStatus(),
    ).toBe(409);
    expect(
      toHttpError(new MetaWhatsAppApiError('x', 400, 131030)).getStatus(),
    ).toBe(422);
    expect(toHttpError(new Error('boom'))).toBeInstanceOf(HttpException);
  });
});

describe('MetaTemplatesService', () => {
  it('counts ordered placeholders and rejects gaps', () => {
    expect(countPlaceholders('Заказ {{1}} готов, сумма {{2}} ₸')).toBe(2);
    expect(countPlaceholders('Без переменных')).toBe(0);
    expect(() => countPlaceholders('{{1}} и {{3}}')).toThrow();
  });

  it('creates a template in the shop WABA with examples', async () => {
    const { service: chats, meta } = makeChats(null);
    const templates = new MetaTemplatesService(chats, meta as any);
    await templates.create(ORG, {
      name: 'order_ready',
      category: 'UTILITY',
      language: 'ru',
      body: 'Заказ {{1}} готов',
      examples: ['А-123'],
    });
    expect(meta.createTemplate).toHaveBeenCalledWith(
      connection.wabaId,
      expect.objectContaining({ name: 'order_ready', example: ['А-123'] }),
      'conn-token',
    );
  });

  it('requires an example for every placeholder', async () => {
    const { service: chats, meta } = makeChats(null);
    const templates = new MetaTemplatesService(chats, meta as any);
    await expect(
      templates.create(ORG, {
        name: 'x',
        category: 'UTILITY',
        language: 'ru',
        body: 'Заказ {{1}} на {{2}}',
        examples: ['А-1'],
      }),
    ).rejects.toThrow();
    expect(meta.createTemplate).not.toHaveBeenCalled();
  });
});
