# tools/tests/guards.tftest.hcl - The ceilings stay as narrow as written.


mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  expected_account_id = "000000000000"
}


# A wider action or resource fails here before it reaches a plan
run "ceilings" {
  command = plan

  assert {
    condition     = toset(flatten([for s in data.aws_iam_policy_document.worker_boundary.statement : s.actions])) == toset(["s3:GetObject", "s3:PutObject", "s3:ListBucket"])
    error_message = "A job machine may only read, write, and list job files."
  }

  assert {
    condition     = one(one(data.aws_iam_policy_document.stop_boundary.statement).condition).variable == "aws:ResourceTag/neon1:job"
    error_message = "The shutoff may only end tagged job machines."
  }
}
