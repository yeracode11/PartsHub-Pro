import { BadRequestException, Injectable } from '@nestjs/common';
import { MetaWhatsAppService } from '../meta-whatsapp.service';
import { MetaChatsService, toHttpError } from './meta-chats.service';
import { CreateMetaTemplateDto } from './meta.dto';

/** Сколько разных {{n}} в тексте шаблона. */
export function countPlaceholders(body: string): number {
  const nums = new Set<number>();
  for (const m of body.matchAll(/\{\{\s*(\d+)\s*\}\}/g)) nums.add(Number(m[1]));
  const sorted = [...nums].sort((a, b) => a - b);
  sorted.forEach((n, i) => {
    if (n !== i + 1) {
      throw new BadRequestException(
        'Переменные в тексте должны идти по порядку: {{1}}, {{2}}, {{3}}…',
      );
    }
  });
  return sorted.length;
}

/** Шаблоны сообщений в WhatsApp Business аккаунте магазина (через Meta Graph API). */
@Injectable()
export class MetaTemplatesService {
  constructor(
    private readonly chats: MetaChatsService,
    private readonly meta: MetaWhatsAppService,
  ) {}

  private async account(organizationId: string) {
    const connection = await this.chats.getConnection(organizationId);
    if (!connection.wabaId) {
      throw new BadRequestException(
        'У подключения WhatsApp не указан WABA ID — шаблоны недоступны.',
      );
    }
    return {
      wabaId: connection.wabaId,
      token: this.chats.tokenFor(connection),
    };
  }

  async list(organizationId: string) {
    const { wabaId, token } = await this.account(organizationId);
    try {
      const rows = await this.meta.listTemplates(wabaId, token);
      return rows.map((t) => ({
        ...t,
        placeholders: (() => {
          try {
            return countPlaceholders(t.body);
          } catch {
            return 0;
          }
        })(),
      }));
    } catch (error) {
      throw toHttpError(error);
    }
  }

  async create(organizationId: string, dto: CreateMetaTemplateDto) {
    const examples = (dto.examples ?? []).map((e) => e.trim());
    const count = countPlaceholders(dto.body);
    if (examples.length !== count || examples.some((e) => !e)) {
      throw new BadRequestException(
        `Укажите пример для каждой переменной: нужно ${count}, передано ${examples.filter(Boolean).length}`,
      );
    }
    const { wabaId, token } = await this.account(organizationId);
    try {
      const created = await this.meta.createTemplate(
        wabaId,
        {
          name: dto.name,
          category: dto.category,
          language: dto.language,
          body: dto.body.trim(),
          example: examples,
        },
        token,
      );
      return { name: dto.name, ...created };
    } catch (error) {
      throw toHttpError(error);
    }
  }

  async remove(organizationId: string, name: string) {
    if (!/^[a-z0-9_]{1,512}$/.test(name)) {
      throw new BadRequestException('Некорректное имя шаблона');
    }
    const { wabaId, token } = await this.account(organizationId);
    try {
      await this.meta.deleteTemplate(wabaId, name, token);
      return { ok: true };
    } catch (error) {
      throw toHttpError(error);
    }
  }
}
