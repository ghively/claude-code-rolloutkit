# Least-privilege IAM for Claude Code on Amazon Bedrock.
#
# Creates:
#   - aws_iam_policy.claude_code_bedrock: the actions the Claude Code Bedrock
#     docs list, scoped to Anthropic models and to this account's profiles.
#   - aws_iam_role.claude_code_developer: a role developers assume (for
#     example through an IAM Identity Center permission set) to run Claude Code.
#
# Placeholders: account 123456789012 and the trusted principal. Review with
# your AWS team before applying. Not applied by the author; see README.

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

data "aws_iam_policy_document" "claude_code_bedrock" {
  statement {
    sid    = "InvokeAnthropicModelsThroughProfiles"
    effect = "Allow"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:GetInferenceProfile",
    ]
    resources = [
      "arn:aws:bedrock:us-*:${var.account_id}:inference-profile/us.anthropic.*",
      "arn:aws:bedrock:us-*:${var.account_id}:application-inference-profile/*",
      "arn:aws:bedrock:us-*::foundation-model/anthropic.*",
    ]
  }

  statement {
    sid       = "ListInferenceProfilesForModelDiscovery"
    effect    = "Allow"
    actions   = ["bedrock:ListInferenceProfiles"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "claude_code_bedrock" {
  name        = "northwind-claude-code-bedrock"
  description = "Claude Code on Amazon Bedrock: invoke Anthropic models only"
  policy      = data.aws_iam_policy_document.claude_code_bedrock.json
  tags        = var.tags
}

data "aws_iam_policy_document" "developer_trust" {
  statement {
    sid     = "AllowTrustedPrincipalToAssume"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = [var.trusted_principal_arn]
    }
  }
}

resource "aws_iam_role" "claude_code_developer" {
  name                 = "northwind-claude-code-developer"
  description          = "Assumed by engineers to run Claude Code against Bedrock"
  assume_role_policy   = data.aws_iam_policy_document.developer_trust.json
  max_session_duration = 43200 # 12 hours, one working day
  tags                 = var.tags
}

resource "aws_iam_role_policy_attachment" "claude_code_developer" {
  role       = aws_iam_role.claude_code_developer.name
  policy_arn = aws_iam_policy.claude_code_bedrock.arn
}

output "developer_role_arn" {
  value = aws_iam_role.claude_code_developer.arn
}
