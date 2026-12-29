# azure-copy-prod/main.tf - Production's copy: data daily, locked for 35 days; logs every six days. Not applied
# until a "deploy", and only after the privacy policy names Microsoft. Apply azure-copy-dev first: it turns on the
# account's token issuer.


data "aws_iam_outbound_web_identity_federation" "this" {}


module "copy" {
  source = "../azure-copy"

  env                 = "prod"
  expected_account_id = var.expected_account_id
  issuer              = data.aws_iam_outbound_web_identity_federation.this.issuer_identifier
  alert_email         = var.alert_email
  age_recipient       = var.age_recipient
  location            = var.location
  # Server logs only: no sign-in logs, and none from Neo, whose logs the policy keeps 14 days
  log_groups      = var.log_groups
  locked          = true
  data_schedule   = "rate(1 day)"
  data_alarm_days = 2
  budget_start    = var.budget_start
  # A file can hold events up to eight days older than itself, and the policy keeps server logs 90 days
  log_days = 80
}


output "storage_account" {
  value = module.copy.storage_account
}
