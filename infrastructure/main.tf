provider "aws" {
  access_key                  = "test"
  secret_key                  = "test"
  region                      = "us-east-1"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  endpoints {
    apigateway = "http://localhost:4566"
    dynamodb   = "http://localhost:4566"
    lambda     = "http://localhost:4566"
    iam        = "http://localhost:4566"
  }
}

# 1. DynamoDB Table with Streams
resource "aws_dynamodb_table" "batman_table" {
  name           = "batman-cdc-table"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "Id"
  stream_enabled = true
  stream_view_type = "NEW_AND_OLD_IMAGES"
  attribute {
    name = "Id"
    type = "S"
  }
}

# 2. IAM Roles (Simulated)
resource "aws_iam_role" "lambda_role" {
  name = "batman-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

# 3. API Lambda (Pointing to your local zip)
resource "aws_lambda_function" "api_lambda" {
  function_name = "batman-api-handler"
  role          = aws_iam_role.lambda_role.arn
  handler       = "bootstrap"
  runtime       = "provided.al2023"
  filename      = "../src/api.zip" # Adjust path
  source_code_hash = filebase64sha256("../src/api.zip")
}

# 4. Stream Processor Lambda
resource "aws_lambda_function" "stream_processor" {
  function_name = "batman-stream-processor"
  role          = aws_iam_role.lambda_role.arn
  handler       = "bootstrap"
  runtime       = "provided.al2023"
  filename      = "../src/stream.zip" # Adjust path
  source_code_hash = filebase64sha256("../src/stream.zip")
}

# 5. Connect DynamoDB Stream to Lambda (The CDC Trigger)
resource "aws_lambda_event_source_mapping" "stream_trigger" {
  event_source_arn = aws_dynamodb_table.batman_table.stream_arn
  function_name    = aws_lambda_function.stream_processor.arn
  starting_position = "LATEST"
  batch_size        = 10
}

# 6. API Gateway (Simplified for LocalStack)
resource "aws_apigatewayv2_api" "batman_api" {
  name          = "batman-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "lambda" {
  api_id             = aws_apigatewayv2_api.batman_api.id
  integration_type   = "AWS_PROXY"
  integration_uri    = aws_lambda_function.api_lambda.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "post_item" {
  api_id    = aws_apigatewayv2_api.batman_api.id
  route_key = "POST /items"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}