import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  IsArray,
  IsIn,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  MinLength,
} from 'class-validator';

export class CreateMetaTemplateDto {
  /** Только латиница в нижнем регистре, цифры и _: так требует Meta. */
  @Matches(/^[a-z0-9_]{1,512}$/, {
    message: 'Имя шаблона: только латиница в нижнем регистре, цифры и _',
  })
  name: string;

  @IsIn(['UTILITY', 'MARKETING'])
  category: 'UTILITY' | 'MARKETING';

  @Matches(/^[a-z]{2}(_[A-Z]{2})?$/, { message: 'Язык: ru, kk, en_US…' })
  language: string;

  @IsString()
  @MinLength(1)
  @MaxLength(1024)
  body: string;

  /** Примеры значений для {{1}}, {{2}}… — Meta требует их для модерации. */
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(20)
  @IsString({ each: true })
  @MaxLength(200, { each: true })
  examples?: string[];
}

export class SendMetaTextDto {
  @IsString()
  @MinLength(1)
  @MaxLength(4096)
  text: string;
}

export class SendMetaTemplateDto {
  @Matches(/^[a-z0-9_]{1,512}$/)
  name: string;

  @Matches(/^[a-z]{2}(_[A-Z]{2})?$/)
  language: string;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(20)
  @IsString({ each: true })
  @MaxLength(1024, { each: true })
  @Type(() => String)
  params?: string[];

  /** Текст с подставленными значениями — для истории чата. */
  @IsOptional()
  @IsString()
  @MaxLength(4096)
  preview?: string;
}
