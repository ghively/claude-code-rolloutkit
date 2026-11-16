variable "region" {
  description = "AWS region Claude Code calls Bedrock in."
  type        = string
  default     = "us-east-1"
}

variable "account_id" {
  description = "AWS account that hosts Bedrock for Claude Code. Placeholder."
  type        = string
  default     = "123456789012"
}

variable "trusted_principal_arn" {
  description = "Principal allowed to assume the developer role, such as an IAM Identity Center permission set role. Placeholder."
  type        = string
  default     = "arn:aws:iam::123456789012:root"
}

variable "tags" {
  description = "Tags for cost allocation."
  type        = map(string)
  default = {
    owner       = "platform-ai"
    cost-center = "engineering-ai"
    app         = "claude-code"
  }
}
