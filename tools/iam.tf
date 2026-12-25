# tools/iam.tf - Permission ceilings for the roles neon1's short-lived tool machines use.
#
# neon1-harness creates the roles and their machines. The ceilings live here, where only a person
# applies, so a change there can't widen what a tool machine may do.


# Job bucket and job tag, as neon1-harness infra/jobs names them
locals {
  job_bucket_arn = "arn:aws:s3:::neon1-jobs-${var.expected_account_id}"
}


# --- A job machine: its own job files and nothing else ---


data "aws_iam_policy_document" "worker_boundary" {
  statement {
    sid       = "JobFiles"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${local.job_bucket_arn}/jobs/*"]
  }

  statement {
    sid       = "ListJobFiles"
    actions   = ["s3:ListBucket"]
    resources = [local.job_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["jobs/*"]
    }
  }
}

resource "aws_iam_policy" "worker_boundary" {
  name        = "neon1-tools-worker-boundary"
  description = "Ceiling for job machines: job files only"
  policy      = data.aws_iam_policy_document.worker_boundary.json
}


# --- The outside shutoff: ends job machines only ---


data "aws_iam_policy_document" "stop_boundary" {
  statement {
    sid       = "EndJobMachines"
    actions   = ["ec2:TerminateInstances"]
    resources = ["arn:aws:ec2:us-east-1:${var.expected_account_id}:instance/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/neon1:job"
      values   = ["true"]
    }
  }
}

resource "aws_iam_policy" "stop_boundary" {
  name        = "neon1-tools-stop-boundary"
  description = "Ceiling for the job shutoff: ends tagged job machines only"
  policy      = data.aws_iam_policy_document.stop_boundary.json
}
