import { util } from '@aws-appsync/utils';

// 방명록 등록: 빈칸·글자 수 확인 후 DynamoDB에 저장
export function request(ctx) {
  const name = (ctx.args.name || '').trim();
  const message = (ctx.args.message || '').trim();
  if (name.length === 0 || message.length === 0) {
    util.error('이름과 메시지를 모두 입력해 주세요.', 'ValidationError');
  }
  if (name.length > 10) util.error('이름은 10자 이내로 입력해 주세요.', 'ValidationError');
  if (message.length > 100) util.error('메시지는 100자 이내로 입력해 주세요.', 'ValidationError');

  const id = util.autoId();
  const createdAt = util.time.nowISO8601();
  return {
    operation: 'PutItem',
    key: util.dynamodb.toMapValues({ pk: 'GUESTBOOK', sk: `${createdAt}#${id}` }),
    attributeValues: util.dynamodb.toMapValues({ id, name, message, createdAt }),
  };
}

export function response(ctx) {
  if (ctx.error) util.error(ctx.error.message, ctx.error.type);
  return ctx.result;
}
