#!/usr/bin/env bash
# 3주차: 방명록 백엔드 (DynamoDB + AppSync + IAM) - CloudShell, ap-northeast-2
set -euo pipefail
REGION=ap-northeast-2
ACC=$(aws sts get-caller-identity --query Account --output text)
TABLE=Guestbook
ROLE=selfintro-appsync-dynamodb-role
API_NAME=selfintro-guestbook-api
HERE=$(cd "$(dirname "$0")" && pwd)

echo "== 1. DynamoDB 테이블 $TABLE (PK pk, SK sk)"
if ! aws dynamodb describe-table --table-name $TABLE >/dev/null 2>&1; then
  aws dynamodb create-table --table-name $TABLE \
    --attribute-definitions AttributeName=pk,AttributeType=S AttributeName=sk,AttributeType=S \
    --key-schema AttributeName=pk,KeyType=HASH AttributeName=sk,KeyType=RANGE \
    --billing-mode PAY_PER_REQUEST >/dev/null
  aws dynamodb wait table-exists --table-name $TABLE
fi
TABLE_ARN=$(aws dynamodb describe-table --table-name $TABLE --query Table.TableArn --output text)
echo "   $TABLE_ARN"

echo "== 2. AppSync 서비스 역할 $ROLE (PutItem, Query만 허용)"
if ! aws iam get-role --role-name $ROLE >/dev/null 2>&1; then
  aws iam create-role --role-name $ROLE --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"appsync.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
fi
aws iam put-role-policy --role-name $ROLE --policy-name guestbook-least-privilege --policy-document "{
 \"Version\":\"2012-10-17\",
 \"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"dynamodb:PutItem\",\"dynamodb:Query\"],\"Resource\":\"$TABLE_ARN\"}]}"
ROLE_ARN=$(aws iam get-role --role-name $ROLE --query Role.Arn --output text)

echo "== 3. AppSync API $API_NAME (API 키 인증)"
API=$(aws appsync list-graphql-apis --query "graphqlApis[?name=='$API_NAME'].apiId" --output text)
if [ -z "$API" ]; then
  API=$(aws appsync create-graphql-api --name $API_NAME --authentication-type API_KEY --query graphqlApi.apiId --output text)
fi
EXP=$(( $(date +%s) + 30*24*3600 ))
KEY=$(aws appsync list-api-keys --api-id $API --query 'apiKeys[0].id' --output text)
if [ "$KEY" = "None" ]; then
  KEY=$(aws appsync create-api-key --api-id $API --expires $EXP --description "selfintro guestbook" --query apiKey.id --output text)
fi

echo "== 4. 스키마"
aws appsync start-schema-creation --api-id $API --definition fileb://$HERE/appsync/schema.graphql >/dev/null
for i in $(seq 1 20); do
  S=$(aws appsync get-schema-creation-status --api-id $API --query status --output text)
  [ "$S" = "SUCCESS" ] && break
  [ "$S" = "FAILED" ] && { aws appsync get-schema-creation-status --api-id $API; exit 1; }
  sleep 2
done
echo "   schema $S"

echo "== 5. 데이터 소스 + 리졸버"
if ! aws appsync get-data-source --api-id $API --name GuestbookTable >/dev/null 2>&1; then
  aws appsync create-data-source --api-id $API --name GuestbookTable --type AMAZON_DYNAMODB \
    --service-role-arn "$ROLE_ARN" \
    --dynamodb-config tableName=$TABLE,awsRegion=$REGION >/dev/null
fi
put_resolver () { # type field file
  if aws appsync get-resolver --api-id $API --type-name $1 --field-name $2 >/dev/null 2>&1; then
    aws appsync update-resolver --api-id $API --type-name $1 --field-name $2 --data-source-name GuestbookTable \
      --runtime name=APPSYNC_JS,runtimeVersion=1.0.0 --code file://$3 >/dev/null
  else
    aws appsync create-resolver --api-id $API --type-name $1 --field-name $2 --data-source-name GuestbookTable \
      --runtime name=APPSYNC_JS,runtimeVersion=1.0.0 --code file://$3 >/dev/null
  fi
  echo "   $1.$2 ok"
}
put_resolver Mutation addMessage $HERE/appsync/resolvers/addMessage.js
put_resolver Query listMessages $HERE/appsync/resolvers/listMessages.js

URL=$(aws appsync get-graphql-api --api-id $API --query 'graphqlApi.uris.GRAPHQL' --output text)
echo
echo "API_ID=$API"
echo "GRAPHQL_URL=$URL"
echo "API_KEY=$KEY  (만료: $(date -d @$EXP +%F))"
