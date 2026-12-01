import { util } from '@aws-appsync/utils';

// 방명록 조회: 한 파티션(GUESTBOOK)을 정렬 키(작성 시간) 내림차순으로 Query
// limit(최대 100)씩 나눠 주고, 남은 글이 있으면 nextToken을 돌려준다.
export function request(ctx) {
  const limit = Math.min(ctx.args.limit || 50, 100);
  const req = {
    operation: 'Query',
    query: {
      expression: 'pk = :pk',
      expressionValues: util.dynamodb.toMapValues({ ':pk': 'GUESTBOOK' }),
    },
    scanIndexForward: false,
    limit,
  };
  if (ctx.args.nextToken) req.nextToken = ctx.args.nextToken;
  return req;
}

export function response(ctx) {
  if (ctx.error) util.error(ctx.error.message, ctx.error.type);
  return { items: ctx.result.items, nextToken: ctx.result.nextToken };
}
