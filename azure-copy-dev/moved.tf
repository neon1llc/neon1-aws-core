# azure-copy-dev/moved.tf - These moved into ../azure-copy, which production shares

moved {
  from = aws_s3_bucket.staging
  to   = module.copy.aws_s3_bucket.staging
}

moved {
  from = aws_s3_bucket_public_access_block.staging
  to   = module.copy.aws_s3_bucket_public_access_block.staging
}

moved {
  from = aws_s3_bucket_lifecycle_configuration.staging
  to   = module.copy.aws_s3_bucket_lifecycle_configuration.staging
}

moved {
  from = aws_iam_role.job
  to   = module.copy.aws_iam_role.job
}

moved {
  from = aws_iam_role_policy.job
  to   = module.copy.aws_iam_role_policy.job
}

moved {
  from = aws_cloudwatch_log_group.job
  to   = module.copy.aws_cloudwatch_log_group.job
}

moved {
  from = aws_lambda_function.job
  to   = module.copy.aws_lambda_function.job
}

moved {
  from = aws_iam_role.schedule
  to   = module.copy.aws_iam_role.schedule
}

moved {
  from = aws_iam_role_policy.schedule
  to   = module.copy.aws_iam_role_policy.schedule
}

moved {
  from = aws_scheduler_schedule.job
  to   = module.copy.aws_scheduler_schedule.job
}

moved {
  from = aws_cloudwatch_metric_alarm.missed
  to   = module.copy.aws_cloudwatch_metric_alarm.missed
}

moved {
  from = azurerm_resource_group.copy
  to   = module.copy.azurerm_resource_group.copy
}

moved {
  from = azurerm_consumption_budget_resource_group.copy
  to   = module.copy.azurerm_consumption_budget_resource_group.copy
}

moved {
  from = random_id.account
  to   = module.copy.random_id.account
}

moved {
  from = azurerm_storage_account.copy
  to   = module.copy.azurerm_storage_account.copy
}

moved {
  from = azurerm_storage_container.copy
  to   = module.copy.azurerm_storage_container.copy
}

moved {
  from = azurerm_storage_container_immutability_policy.data
  to   = module.copy.azurerm_storage_container_immutability_policy.data
}

moved {
  from = azurerm_storage_management_policy.expire
  to   = module.copy.azurerm_storage_management_policy.expire
}

moved {
  from = azurerm_user_assigned_identity.job
  to   = module.copy.azurerm_user_assigned_identity.job
}

moved {
  from = azurerm_federated_identity_credential.job
  to   = module.copy.azurerm_federated_identity_credential.job
}

moved {
  from = azurerm_role_definition.writer
  to   = module.copy.azurerm_role_definition.writer
}

moved {
  from = azurerm_role_assignment.job
  to   = module.copy.azurerm_role_assignment.job
}

moved {
  from = azurerm_role_assignment.restore
  to   = module.copy.azurerm_role_assignment.restore
}
