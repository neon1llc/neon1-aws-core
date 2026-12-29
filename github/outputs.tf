# github/outputs.tf - Role ARNs to set as repository variables in each repository.


# The GitHub OIDC provider every role trusts
output "oidc_provider_arn" {
  description = "GitHub sign-in provider every role trusts"
  value       = aws_iam_openid_connect_provider.github.arn
}


# Set as AWS_DEPLOY_ROLE_ARN in neon1-site
output "site_deploy_role_arn" {
  description = "Role neon1-site's deploys assume"
  value       = aws_iam_role.site_deploy.arn
}


# Set as AWS_TERRAFORM_ROLE_ARN in neon1-aws-core
output "terraform_role_arn" {
  description = "Role this repository's Terraform applies assume"
  value       = aws_iam_role.terraform.arn
}


# Set as AWS_TERRAFORM_PLAN_ROLE_ARN in neon1-aws-core
output "terraform_plan_role_arn" {
  description = "Role this repository's Terraform plans assume"
  value       = aws_iam_role.plan.arn
}
