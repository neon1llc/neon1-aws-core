# backup-account/tests/emergency.tftest.hcl - Offline checks that the emergency way in stays narrow.
# Usage: terraform -chdir=backup-account test


mock_provider "aws" {
  override_during = plan

  mock_data "aws_ssm_parameter" {
    # The provider wants at least 1,000 characters
    defaults = { value = "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789" }
  }
}

mock_provider "aws" {
  alias           = "backup"
  override_during = plan
}

# Both are imported in main.tf, which a stand-in provider can't do
override_resource {
  target = aws_organizations_organization.this
}

override_resource {
  target = aws_iam_role.entry
}

# Known only once made, and the policies name them
override_resource {
  target          = aws_organizations_account.backup
  override_during = plan
  values          = { id = "111111111111" }
}

override_resource {
  target          = aws_iam_saml_provider.google
  override_during = plan
  values          = { arn = "arn:aws:iam::111111111111:saml-provider/google-workspace" }
}

override_resource {
  target          = aws_iam_role.restore
  override_during = plan
  values          = { arn = "arn:aws:iam::111111111111:role/neon1-restore" }
}

variables {
  expected_account_id    = "000000000000"
  google_metadata_sha256 = "ab6c5f3237f551d208fc2ca5225a4cca20b3fd638794a804f0ed5549d5041734"
}

run "only_one_google_account_may_enter" {
  command = plan

  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role.emergency.assume_role_policy).Statement :
      s.Action == "sts:AssumeRoleWithSAML" && s.Condition.StringEquals["SAML:sub"] == var.emergency_email &&
    s.Condition.StringEquals["SAML:aud"] == "https://signin.aws.amazon.com/saml"])
    error_message = "The emergency role must be open only to one Google account, through AWS's own sign-in address."
  }

  assert {
    condition     = aws_iam_role.emergency.max_session_duration == 3600
    error_message = "An emergency session must end within an hour."
  }
}

run "it_cannot_touch_copies_or_permissions" {
  command = plan

  # Every action it has that isn't a read, so a new one has to be added here on purpose
  assert {
    condition = toset(flatten([for s in jsondecode(aws_iam_role_policy.emergency.policy).Statement : [
      for a in flatten([s.Action]) : a if !can(regex("^[a-z0-9]+:(Get|List|Describe|Query$|Scan$|BatchGet)", a)) && !startswith(a, "cloudshell:")
      ]])) == toset([
      "backup:StartRestoreJob", "iam:PassRole", "dynamodb:DeleteTable",
      "s3:CreateBucket", "s3:PutBucketVersioning", "s3:DeleteObject", "s3:DeleteObjectVersion", "s3:DeleteBucket",
    ])
    error_message = "The emergency role gained an action that changes something."
  }

  # Data can be read only from what was restored
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.emergency.policy).Statement :
      alltrue([for r in flatten([s.Resource]) : strcontains(r, "neon1-restored-")])
    if anytrue([for a in flatten([s.Action]) : contains(["dynamodb:Scan", "dynamodb:DeleteTable", "s3:GetObject", "s3:DeleteObject", "s3:DeleteBucket"], a)])])
    error_message = "Reading and deleting must stay on neon1-restored-* tables and buckets."
  }
}

run "metadata_nobody_reviewed_is_refused" {
  command = plan

  variables {
    google_metadata_sha256 = ""
  }

  expect_failures = [aws_iam_saml_provider.google]
}

run "a_sign_in_is_noticed" {
  command = plan

  assert {
    condition     = aws_cloudwatch_event_rule.entered.state == "ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS"
    error_message = "The rule must receive read-only events, or a sign-in sends no email."
  }
}
