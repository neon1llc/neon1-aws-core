# github/modules/app-deploy/outputs.tf - What the caller reads back: the role to name in the app's repository.

output "role_arn" {
  description = "Set as AWS_DEV_DEPLOY_ROLE_ARN or AWS_PROD_DEPLOY_ROLE_ARN in the app's repository."
  value       = aws_iam_role.deploy.arn
}
