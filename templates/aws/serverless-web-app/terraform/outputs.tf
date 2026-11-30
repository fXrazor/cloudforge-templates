output "site_url" {
  description = "Address of the web front end. Upload your build to the site bucket."
  value       = "https://${aws_cloudfront_distribution.site.domain_name}"
}

output "api_url" {
  description = "Base address of the API. Calls need a Cognito ID token in the Authorization header."
  value       = aws_apigatewayv2_api.http.api_endpoint
}

output "user_pool_id" {
  description = "Cognito user pool for your front end's sign-in configuration."
  value       = aws_cognito_user_pool.users.id
}

output "user_pool_client_id" {
  description = "Cognito app client ID for your front end."
  value       = aws_cognito_user_pool_client.web.id
}
