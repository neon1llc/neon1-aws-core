# azure-copy-prod/main.tf - Production's copy: data daily, kept 35 days; logs every six days. Not applied
# until a "deploy", and only after the privacy policy names Microsoft. Apply azure-copy-dev first: it turns on the
# account's token issuer. Set locked = true only after a copy has been restored with the production key.


data "aws_iam_outbound_web_identity_federation" "this" {}


module "copy" {
  source = "../azure-copy"

  env                 = "prod"
  expected_account_id = var.expected_account_id
  issuer              = data.aws_iam_outbound_web_identity_federation.this.issuer_identifier
  alert_email         = var.alert_email
  age_recipient       = var.age_recipient
  location            = var.location
  # The portal's two server logs, both kept 90 days in AWS. Adding one means checking the privacy policy first
  log_groups      = ["/aws/lambda/1neon-prod-api", "/aws/apigateway/1neon-prod"]
  locked          = var.locked
  data_schedule   = "rate(1 day)"
  log_window_days = 14
  ping_data       = var.ping_data
  ping_logs       = var.ping_logs
  # Production's data is a few megabytes; a copy that outgrows this fails and is reported
  memory       = 512
  budget_start = var.budget_start
  # A file can hold events up to fourteen days older than itself, and the policy keeps server logs 90 days
  log_days = 75
}


output "storage_account" {
  value = module.copy.storage_account
}
