# Claude Code on Amazon Bedrock

Some Northwind teams must keep model traffic inside the company AWS
organization. This folder shows how to run Claude Code against Amazon Bedrock,
based on the [Bedrock page](https://code.claude.com/docs/en/amazon-bedrock).

**Honest note:** I had not used Bedrock before building this. Everything here
comes from the Claude Code docs and AWS IAM basics. It has not been applied to
a real AWS account. Review it with your AWS team before you use it.

## Files

| File | What it is |
| --- | --- |
| `bedrock.env.example` | Variables for one developer shell |
| `managed-settings.d/20-bedrock.json` | Settings to merge into a tier: Bedrock as the only provider, region, pinned models, guardrail headers |
| `iam-policy-developer.json` | What developers need day to day |
| `iam-policy-admin-onetime.json` | What an admin needs once to enable model access |
| `terraform/` | The developer policy and a role, as Terraform |

## Steps

1. **Enable model access once per account.** In the Bedrock console, pick an
   Anthropic model in the Model catalog and submit the use case form. With AWS
   Organizations you can do it once from the management account with the
   `PutUseCaseForModelAccess` API. That is what `iam-policy-admin-onetime.json`
   is for.
2. **Give developers the role.** Apply `terraform/` (or attach
   `iam-policy-developer.json` to an IAM Identity Center permission set).
3. **Set credentials.** Claude Code uses the AWS SDK default chain. Use IAM
   Identity Center: `aws sso login --profile northwind-claude`. The settings file sets
   `awsAuthRefresh` so Claude Code runs that command when credentials expire.
   Do not hand out IAM user access keys.
4. **Turn Bedrock on.** Merge the Bedrock settings into the group's tier, check
   the result, and deploy it as `managed-settings.json` on Bedrock users' machines:
   ```bash
   jq -s '.[0] * .[1]' managed-settings/standard.json \
     bedrock/managed-settings.d/20-bedrock.json > /tmp/managed-settings.json
   bash managed-settings/validate.sh /tmp/managed-settings.json
   ```
   The result sets `CLAUDE_CODE_USE_BEDROCK=1`, `AWS_REGION` and `AWS_PROFILE`, and
   `allowedProviders` is `["bedrock"]` only. Do not just put the file in
   `managed-settings.d/` next to an unchanged tier. Claude Code combines lists
   across files, so the Anthropic API would stay allowed. If you do want separate
   files, remove `allowedProviders` from the tier first.
5. **Pin models.** Without pins, the `opus` and `sonnet` aliases follow Claude
   Code's built-in defaults, which can change with an update. The IDs in the
   file are the docs' examples. Replace them with the IDs enabled in your
   account. The docs also warn that an unpinned primary model bills at the Opus rate.
6. **Check it.** Run `/status` in Claude Code to see the resolved region and provider.

## IAM: what is in the policy and why

The docs list these actions: `bedrock:InvokeModel`,
`bedrock:InvokeModelWithResponseStream`, `bedrock:ListInferenceProfiles`,
`bedrock:GetInferenceProfile`, plus `aws-marketplace:ViewSubscriptions` and
`aws-marketplace:Subscribe` (only when called by Bedrock). Nothing else is added.

Least-privilege changes from the docs' example:

- Resources are narrowed from `*` to Anthropic foundation models, `us.anthropic.*`
  inference profiles, and this account's application inference profiles, in
  `us-*` regions. Cross-region `us.` profiles route across US regions, so the
  foundation model ARN keeps a region wildcard.
- `ListInferenceProfiles` is in its own statement with `Resource: "*"`, since a
  list call is not tied to one profile. Claude Code uses it to discover
  profiles. Unverified: whether AWS accepts a narrower resource for this action.
- The marketplace permissions are split into the one-time admin policy.
  Developers do not need to subscribe to models.

## Region and model notes

- Region order: `AWS_REGION`, then `AWS_DEFAULT_REGION`, then the profile's
  region, then `us-east-1`.
- Cross-region profile prefixes: `us.` for `us-*`, `eu.` for `eu-*`, `apac.`
  for `ap-*`, `us-gov.` for GovCloud, `global.` otherwise.
  `ANTHROPIC_BEDROCK_REGION_PREFIX` changes the preferred prefix.
- WebSearch is not available on Bedrock. `/logout` does not apply.
- Prompt caching may not be available in every region.
- Create a dedicated AWS account for Claude Code if you can. The docs suggest
  it for cost tracking and access control.

## Things that change on Bedrock

- **No server-managed settings.** If `CLAUDE_CODE_USE_BEDROCK` is set, Claude
  Code skips the claude.ai settings fetch. Bedrock users get policy only by
  MDM or file. A self-hosted Claude apps gateway is the documented way to get
  remote delivery on Bedrock.
- **claude.ai org model controls do not apply.** Use `availableModels` and
  pinned model variables in managed settings instead.
- **Bedrock Guardrails** can add content filtering on AWS's side. The settings file
  sends the guardrail headers through `ANTHROPIC_CUSTOM_HEADERS`, as the docs
  show. `northwind-cde-guardrail` is a placeholder. Check the AWS Guardrails
  docs for which sensitive-information filters fit card data. It is a second
  layer, not a replacement for keeping card data out of scope.

## What was checked

The JSON files parse in CI, and the merged policies pass `validate.sh`. In the
live-client test, Claude Code reads the merged policy as allowing Amazon Bedrock
only. No request was sent to AWS. The Terraform was not run (no Terraform in the build
environment), so `terraform validate` is still to do.
