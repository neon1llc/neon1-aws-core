# tools/outputs.tf - What neon1-harness reads to attach the ceilings.


# Parameters rather than remote state, so the tools repository needs no access to this stack's state
resource "aws_ssm_parameter" "boundary" {
  for_each = {
    worker = aws_iam_policy.worker_boundary.arn
    stop   = aws_iam_policy.stop_boundary.arn
  }

  name  = "/neon1-aws-core/tools/${each.key}_boundary_arn"
  type  = "String"
  value = each.value
}
