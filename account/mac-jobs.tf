# account/mac-jobs.tf - The stored key for unattended work on the Mac: Tally's row copy and heartbeat, the operator
# sign-in count, and the session health check. It can do those things and nothing else. Its access key is made by
# hand and kept in the Keychain, so no secret is in state. A dev stop doesn't reach it: Tally's rows keep arriving.


resource "aws_iam_user" "mac_jobs" {
  name = "neon1-mac-jobs"
}

data "aws_iam_policy_document" "mac_jobs" {
  # Tally's rows in the admin dev table, and no other rows
  statement {
    sid       = "TallyRows"
    actions   = ["dynamodb:BatchWriteItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${data.aws_caller_identity.current.account_id}:table/neon1-admin-dev-snapshots"]
    condition {
      test     = "ForAllValues:StringEquals"
      variable = "dynamodb:LeadingKeys"
      values   = ["TALLY"]
    }
  }
  statement {
    sid       = "TallyHeartbeat"
    actions   = ["cloudwatch:PutMetricData"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["Tally"]
    }
  }
  # The health check looks for job machines left running
  statement {
    sid       = "JobMachines"
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }
}

resource "aws_iam_user_policy" "mac_jobs" {
  name   = "three-jobs"
  user   = aws_iam_user.mac_jobs.name
  policy = data.aws_iam_policy_document.mac_jobs.json
}
