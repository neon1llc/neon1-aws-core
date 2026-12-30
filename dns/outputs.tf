# dns/outputs.tf - The DMARC and BIMI values as published, for checking against live DNS.


output "dmarc" {
  description = "DMARC record as published"
  value       = local.dmarc_value
}


output "bimi" {
  description = "BIMI record as published; null when there is none"
  value       = one(aws_route53_record.bimi[*].records)
}
