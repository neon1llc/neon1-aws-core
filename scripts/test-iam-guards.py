#!/usr/bin/env python3

# scripts/test-iam-guards.py - Checks the github stack's IAM trust and permission ceilings in source, without AWS credentials.
# Usage: python3 scripts/test-iam-guards.py

import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def statement_block(policy: str, sid: str) -> str:
    """Return one policy statement, so checks stay scoped to the intended SID.

    :raises AssertionError: when no statement has that SID
    """
    match = re.search(
        rf"statement\s*\{{(?:(?!\n\s*statement\s*\{{).)*?sid\s*=\s*\"{re.escape(sid)}\"(?:(?!\n\s*statement\s*\{{).)*",
        policy,
        re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"missing IAM statement {sid}")
    return match.group(0)


def check_release(plans: str, deploy: str) -> None:
    """Fail when anything but a deploy started by hand on main can take the apply role or apply."""
    if "vars.AWS_TERRAFORM_ROLE_ARN }}\n          aws-region" in plans or "terraform -chdir=\"$STACK\" apply" in plans:
        raise AssertionError("terraform.yml plans with the read-only role and applies nothing")
    triggers = deploy.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
    if re.findall(r"^  (\w+):", triggers, re.M) != ["workflow_dispatch"]:
        raise AssertionError("deploy.yml starts only by hand")
    ship = deploy.split("\n  ship:\n", 1)[1].split("\n  headers:\n", 1)[0]
    if "github.ref == 'refs/heads/main'" not in ship.split("steps:")[0] or deploy.count("role-to-assume") != 1 or "role-to-assume" not in ship:
        raise AssertionError("only the deploy job, on main, may take the apply role")
    if '--approve "$CODE"' not in ship or ".github/release.sh approved" not in ship:
        raise AssertionError("an apply needs an approved plan")


def check_trust(source: str) -> None:
    """Fail when a deploy or Terraform role stops trusting only its repository's exact main-branch subject."""
    required_roles = {
        "site_deploy": "aws_iam_role.site_deploy",
        "terraform": "aws_iam_role.terraform",
        "portal_deploy": "aws_iam_role.portal_deploy",
        "portal_terraform": "aws_iam_role.portal_terraform",
        "chat_terraform": "aws_iam_role.chat_terraform",
    }
    for key, role in required_roles.items():
        expected = f'assume_role_policy = data.aws_iam_policy_document.trust["{key}"].json'
        if expected not in source:
            raise AssertionError(f"{role} must use its repository trust policy")

    trust = source.split('data "aws_iam_policy_document" "trust"', 1)[1].split("\n}\n", 1)[0]
    if not re.search(r'actions\s*=\s*\["sts:AssumeRoleWithWebIdentity"\]', trust):
        raise AssertionError("GitHub roles must use web identity trust")
    if not re.search(r'variable\s*=\s*"\$\{local\.oidc_host\}:aud"', trust):
        raise AssertionError("GitHub role trust must constrain the token audience")
    if not re.search(r'variable\s*=\s*"\$\{local\.oidc_host\}:sub"', trust):
        raise AssertionError("GitHub role trust must constrain the subject")
    if not re.search(r'values\s*=\s*\["repo:\$\{each\.value\}:ref:refs/heads/main"\]', trust):
        raise AssertionError("GitHub role trust must match an exact main-branch subject")
    if len(re.findall(r'test\s*=\s*"StringEquals"', trust)) < 2:
        raise AssertionError("GitHub role trust must compare both audience and subject exactly")


def check_boundaries(source: str) -> None:
    """Fail when an app function boundary loses its expected action or resource scope, or grants dynamodb:*."""
    portal = source.split('data "aws_iam_policy_document" "boundary_portal"', 1)[1]
    chat = source.split('data "aws_iam_policy_document" "boundary_chat"', 1)[1]
    portal_table = statement_block(portal, "Table")
    portal_objects = statement_block(portal, "Objects")
    chat_counters = statement_block(chat, "Counters")

    required = [
        ('actions   = ["dynamodb:GetItem"', portal_table),
        ('resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/${local.portal_prefix}*"]', portal_table),
        ('resources = ["arn:aws:s3:::neon1-1neon-*-prod/*"]', portal_objects),
        ('actions   = ["dynamodb:UpdateItem"]', chat_counters),
        # Neo's prod table first; the dev copy (neon1-chat-dev) may follow it
        ('resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/${local.chat_prefix}"', chat_counters),
    ]
    if any(needle not in block for needle, block in required):
        raise AssertionError("an app permission boundary lost its expected action or resource scope")
    if '"dynamodb:*"' in portal_table or '"dynamodb:*"' in chat_counters:
        raise AssertionError("a function boundary grants wildcard DynamoDB actions")


# Fail when a CI role may read a whole parameter path that also holds app or sign-in secrets. SecureStrings
# under the account's default SSM key decrypt for any role allowed to get them, so names must be exact.
def check_parameter_reads(source: str) -> None:
    for path in ("/1neon/prod/*", "/neon1-chat/prod/*", "/bright/prod/*"):
        if f"parameter{path}" in statement_block(source, "PortalParameters"):
            raise AssertionError(f"the Terraform role must read named parameters, not {path}")
    for sid in ("DevParamsRead", "FindDev"):
        if "parameter/neon1-site/dev/*" in statement_block(source, sid):
            raise AssertionError(f"{sid} must not reach the dev gate's keys under /neon1-site/dev/")


# Fail when the plan role, which every pull request can assume, may read through AWS's read-only policy what holds a
# secret: edge store keys (the dev gate's cookie-signing key is one), a sign-in provider, or another repository's
# function or distribution settings.
def check_plan_denies(source: str) -> None:
    policy = source.split('data "aws_iam_policy_document" "plan"', 1)[1].split("\n}\n", 1)[0]
    no_data = statement_block(policy, "NoData")
    for action in (
        "cloudfront-keyvaluestore:GetKey", "cloudfront-keyvaluestore:ListKeys", "cognito-idp:DescribeIdentityProvider",
        "cloudfront:ListDistributions", "cloudfront:ListDistributionsBy*", "ec2:DescribeInstanceAttribute",
    ):
        if f'"{action}"' not in no_data:
            raise AssertionError(f"the plan role must deny {action}")
    functions = statement_block(policy, "NoOtherFunctions")
    for part in (
        '"Deny"', '"lambda:GetFunction"', '"lambda:GetFunctionConfiguration"', '"lambda:ListFunctions"',
        '"lambda:ListVersionsByFunction"', "not_resources = flatten([for name in local.plan_functions",
    ):
        if part not in functions:
            raise AssertionError(f"the plan role must read only its own stacks' functions ({part})")
    distributions = statement_block(policy, "NoOtherDistributions")
    for part in (
        '"Deny"', '"cloudfront:GetDistribution"', '"cloudfront:GetDistributionConfig"', '"StringNotEquals"',
        '"aws:ResourceTag/Project"', '["neon1-site"]',
    ):
        if part not in distributions:
            raise AssertionError(f"the plan role must read only the site's distributions ({part})")


def plan_functions(source: str) -> list[str]:
    """Return the function names the plan role may read, a trailing * standing for a family."""
    return re.findall(r'"([^"]+)"', source.split("plan_functions = [", 1)[1].split("]", 1)[0])


# Fail when a stack owns a function the plan role can't read, since that stack's plan would be refused, or when a name
# on the list covers more than the functions these stacks own.
def check_plan_functions(source: str, stacks: list[str]) -> None:
    allowed = plan_functions(source)
    owned = set()
    for stack in stacks:
        meter = re.search(r'\bmeter\s*=\s*"([^"]+)"', stack)
        for block in stack.split('resource "aws_lambda_function"')[1:]:
            name = re.search(r'function_name\s*=\s*"([^"]+)"', block).group(1)
            if meter:
                name = name.replace("${local.meter}", meter.group(1))
            owned.add(name.replace("${each.key}", "*"))
    if owned != set(allowed):
        raise AssertionError(f"plan_functions in github/plan.tf must match the stacks: {sorted(owned ^ set(allowed))}")


# Fail when an app's Terraform role may rewrite a function role's trust (handing it to another account) or
# open a function to the public through an invoke grant or a function URL.
def check_function_exposure(source: str) -> None:
    for name in ("portal", "chat"):
        policy = source.split(f'data "aws_iam_policy_document" "{name}_terraform"', 1)[1].split('\nresource "', 1)[0]
        if "iam:UpdateAssumeRolePolicy" in policy:
            raise AssertionError(f"{name}_terraform must not rewrite function role trust")
        if "NoPublicFunctions" not in policy or "NoFunctionUrls" not in policy:
            raise AssertionError(f"{name}_terraform must deny public invoke grants and function URLs")


# Fail when production 1NEON's ceiling reaches dev's buckets or parameters by a loose name pattern.
def check_prod_ceiling(boundaries: str) -> None:
    portal = boundaries.split('data "aws_iam_policy_document" "boundary_portal"', 1)[1].split("\ndata ", 1)[0]
    for loose in ('neon1-1neon-*/*"', 'neon1-1neon-*"', 'parameter/1neon/*"'):
        if loose in portal:
            raise AssertionError(f"the production 1NEON boundary must not match dev resources ({loose})")


# Fail when the operator role could rewrite a policy attached to an identity that has no boundary.
def check_attached_policies(source: str) -> None:
    fixed = statement_block(source, "AttachedPoliciesAreFixed")
    for part in ('"Deny"', "iam:CreatePolicyVersion", "policy/neon1-dev-spend-stop*", "policy/neon1-bedrock-deny"):
        if part not in fixed:
            raise AssertionError(f"the operator role must deny {part}")
    stays = statement_block(source, "BedrockStopStaysOn")
    for part in ('"Deny"', "iam:DetachRolePolicy", "policy/neon1-bedrock-deny"):
        if part not in stays:
            raise AssertionError(f"the operator role must deny {part} for the Bedrock stop")
    roles = statement_block(source, "StopRolesAreFixed")
    for part in ('"Deny"', "iam:DeleteRolePolicy", "iam:PutRolePermissionsBoundary", "role/neon1-eval", "role/neon1-budget-action"):
        if part not in roles:
            raise AssertionError(f"the operator role must deny {part} on the stop's roles")
    budget = statement_block(source, "BedrockBudgetIsFixed")
    for part in ('"Deny"', "budgets:ExecuteBudgetAction", "budgets:ModifyBudget", "budget/neon1-bedrock-*"):
        if part not in budget:
            raise AssertionError(f"the operator role must deny {part}")
    alerts = statement_block(source, "SecurityAlertsStay")
    for part in ('"Deny"', "events:DeleteRule", "events:DisableRule", "events:RemoveTargets", "rule/neon1-account-security-*"):
        if part not in alerts:
            raise AssertionError(f"the operator role must deny {part} on the security alert rules")
    checks = statement_block(source, "ChecksStay")
    for part in ('"Deny"', "lambda:UpdateFunctionCode", "events:DisableRule", "cloudwatch:PutMetricAlarm", "s3:PutObject*", '"neon1-drift", "neon1-product-check"', "neon1-tfstate/drift/*"):
        if part not in checks:
            raise AssertionError(f"the operator role must deny {part} on the checks of production")
    topic = statement_block(source, "SecurityTopicStays")
    for part in ('"Deny"', "sns:DeleteTopic", "sns:Unsubscribe", ":neon1-account-security"):
        if part not in topic:
            raise AssertionError(f"the operator role must deny {part} on the security alert topic")
    regions = statement_block(source, "OnlyOurRegions")
    for part in ('"Deny"', "not_actions", "aws:RequestedRegion", "StringNotEquals", "local.regions"):
        if part not in regions:
            raise AssertionError(f"the operator role's region limit must have {part}")
    import re
    excepted = re.findall(r'"([a-z0-9-]+:[A-Za-z*]+)"', regions.split("resources")[0])
    writes = {"logs:CreateLogGroup", "logs:PutRetentionPolicy", "logs:TagResource", "logs:StartQuery"}
    for action in excepted:
        verb = action.split(":")[1]
        reads = verb.startswith(("Describe", "List", "Get", "Filter", "Lookup", "Invoke"))
        if not reads and action not in writes:
            raise AssertionError(f"the operator role's region limit must not except {action}")
    if not excepted or "*" in [a.split(":")[1] for a in excepted]:
        raise AssertionError("the operator role's region limit must name its exceptions")
    # The whole policy is compared, so neither a third role nor a second statement can be added beside these
    step = source.split('data "aws_iam_policy_document" "operator_step" {', 1)[1].split("\n}\n", 1)[0]
    allowed = 'statement { actions = ["sts:AssumeRole"] resources = [aws_iam_role.daily.arn, aws_iam_role.records_keeper.arn] }'
    if " ".join(step.split()) != allowed:
        raise AssertionError("the operator sign-in must step only into the daily and records-keeper roles")


# Fail when the site's production deploy may write any edge store but the live release's, or a dev role
# trusts a branch Dependabot wrote.
def check_deploy_reach(source: str) -> None:
    switch = statement_block(source, "SwitchRelease")
    if "key-value-store/*" in switch or "data.aws_cloudfront_function.site_router.key_value_store_associations" not in switch:
        raise AssertionError("the site deploy role must switch the live release store only")
    trust = source.split('data "aws_iam_policy_document" "dev_trust"', 1)[1].split("\nresource ", 1)[0]
    if '"StringNotLike"' not in trust or "refs/heads/dependabot/*" not in trust:
        raise AssertionError("the dev deploy roles must refuse Dependabot's branches")


# Fail when an app's deploy role (github/apps.tf) could be taken by a tag, a pull request, or a pattern of branches, could delete
# or open anything, or could change what holds or guards data.
def check_app_deploys(module: str, variables: str, apps: str) -> None:
    trust = module.split('data "aws_iam_policy_document" "trust"', 1)[1].split("\nresource ", 1)[0]
    if trust.count('test     = "StringEquals"') != 3 or "StringLike" in trust or "values   = [var.subject]" not in trust or "values   = [local.workflow]" not in trust:
        raise AssertionError("an app deploy role must trust one exact subject and workflow")
    if ":ref:refs/heads/(dev|main)$" not in variables:
        raise AssertionError("an app deploy role's subject must be a dev or main branch")
    if 'app_branch = { dev = "dev", prod = "main" }' not in apps:
        raise AssertionError("dev roles trust dev and prod roles trust main")
    ship = module.split('data "aws_iam_policy_document" "ship"', 1)[1].split('data "aws_iam_policy_document" "look"', 1)[0]
    actions = set(re.findall(r'"([a-z0-9-]+:[A-Za-z*]+)"', ship))
    for action in actions - {"iam:PermissionsBoundary", "iam:PassedToService", "lambda:Principal"}:
        verb = action.split(":")[1]
        if "*" in verb or (re.match(r"(Delete|Remove|Detach|Attach)", verb) and action != "s3:DeleteObject"):
            raise AssertionError(f"an app deploy role must not have {action}")
    if ship.count('"s3:DeleteObject"') != 1 or '"s3:DeleteObject"' not in statement_block(ship, "StateLock") or "terraform.tfstate.tflock" not in statement_block(ship, "StateLock"):
        raise AssertionError("an app deploy role may delete only its own state lock")
    banned = {
        "iam:CreateRole", "iam:UpdateAssumeRolePolicy", "iam:PutRolePermissionsBoundary", "iam:CreatePolicyVersion", "lambda:CreateFunctionUrlConfig",
        "lambda:UpdateFunctionUrlConfig", "s3:PutBucketPolicy", "s3:PutBucketPublicAccessBlock", "dynamodb:UpdateTable",
        "cloudfront:UpdateDistribution", "route53:ChangeResourceRecordSets", "sqs:CreateQueue", "sqs:SetQueueAttributes",
    }
    if actions & banned:
        raise AssertionError(f"an app deploy role must not have {sorted(actions & banned)}")
    if "iam:PermissionsBoundary" not in statement_block(ship, "BoundedRoles") or "iam:PassedToService" not in statement_block(ship, "PassRoles"):
        raise AssertionError("an app deploy role must keep function roles under their boundary")
    for sid in ("Alarms", "Schedules"):
        before = ship.split(f'sid       = "{sid}"', 1)[0]
        if before.rsplit("for_each", 1)[1].split("\n", 1)[0].strip() != "= local.bounded && local.prod ? [1] : []":
            raise AssertionError(f"a dev deploy role must not have {sid}")
    if 'local.prod ? ["lambda:PutFunctionConcurrency"]' not in ship or ship.count("PutFunctionConcurrency") != 1:
        raise AssertionError("a dev deploy role must not reserve concurrency")
    if "lambda:Principal" not in statement_block(ship, "Invokers"):
        raise AssertionError("an app deploy role may grant invokes only to named AWS services")
    if "/neon1-bright@" not in apps or 'boundary_arn = ""' not in apps.split('"neon1-admin-${env}" = {', 1)[1]:
        raise AssertionError("admin's deploy role must change no IAM")


# Fail when a development function's ceiling names something of production's, or lets it send mail that doesn't say it's from development.
# Development ships without a production approval, so whatever its functions reach, anyone who can push to dev reaches.
def check_dev_ceilings(source: str) -> None:
    for name in ("chat_dev", "portal_dev", "amplify_dev"):
        policy = source.split(f'data "aws_iam_policy_document" "boundary_{name}"', 1)[1].split("\nresource ", 1)[0]
        text = "\n".join(line.split("#", 1)[0] for line in policy.splitlines())
        if name == "amplify_dev" and "neon1-amplify/dev/*" in text:
            raise AssertionError("Amplify's development functions read only the parameters named for them")
        if re.search(r"prod\b|chat_prefix|portal_prefix|source_policy_documents", text):
            raise AssertionError(f"boundary_{name} reaches production")
    # bright's and notify's are written once for both environments
    for name in ("bright", "notify"):
        policy = source.split(f'data "aws_iam_policy_document" "boundary_{name}"', 1)[1].split("\nresource ", 1)[0]
        if 'for_each = each.key == "dev" ? [1] : []' not in statement_block(policy, "Mail"):
            raise AssertionError(f"boundary_{name} must mark development's mail")
    for name, sid in (("portal_dev", "Mail"), ("amplify_dev", "ConnectCodeMail"), ("bright", "Mail"), ("notify", "Mail")):
        policy = source.split(f'data "aws_iam_policy_document" "boundary_{name}"', 1)[1]
        if '"ses:FromDisplayName"' not in statement_block(policy, sid) or '"[DEV] *"' not in statement_block(policy, sid):
            raise AssertionError(f"boundary_{name} must mark development's mail")


# Fail when 1NEON's ceilings don't let its API call its own worker, or let it call another by a pattern.
def check_portal_worker(source: str) -> None:
    for name, prefix in (("portal", "portal_prefix"), ("portal_dev", "portal_dev")):
        policy = source.split(f'data "aws_iam_policy_document" "boundary_{name}"', 1)[1].split("\nresource ", 1)[0]
        block = statement_block(policy, "Worker")
        if 'actions   = ["lambda:InvokeFunction"]' not in block or f'resources = ["arn:aws:lambda:us-east-1:${{local.account}}:function:${{local.{prefix}}}-worker"]' not in block:
            raise AssertionError(f"boundary_{name} must let 1NEON invoke its own worker and no other")


# Fail when bright's ceiling lets it call anything of 1NEON's but the function that ends a sign-in.
def check_bright_portal(source: str) -> None:
    policy = source.split('data "aws_iam_policy_document" "boundary_bright"', 1)[1].split("\nresource ", 1)[0]
    if policy.count("lambda:") != 2 or 'resources = ["arn:aws:lambda:us-east-1:${local.account}:function:1neon-${each.key}-erased"]' not in statement_block(policy, "Portal"):
        raise AssertionError("boundary_bright must let bright invoke 1NEON's erased function and no other")


# Fail when Neo's Terraform role can't manage its own schedules, or reaches past its own rule names.
def check_chat_schedules(source: str) -> None:
    policy = source.split('data "aws_iam_policy_document" "chat_terraform"', 1)[1].split('\nresource "', 1)[0]
    block = statement_block(policy, "Schedules")
    actions = set(re.findall(r'"events:([A-Za-z]+)"', block))
    if actions != {"DescribeRule", "DeleteRule", "RemoveTargets", "ListTargetsByRule", "TagResource", "UntagResource", "ListTagsForResource"}:
        raise AssertionError("neon1-chat's Terraform role manages its schedules with exactly these actions")
    if 'resources = ["arn:aws:events:us-east-1:${local.account}:rule/${local.chat_prefix}-*"]' not in block:
        raise AssertionError("neon1-chat's Terraform role reaches its own rules only")
    rules, targets = statement_block(policy, "ScheduleRules"), statement_block(policy, "ScheduleTargets")
    if rules.count('"Null"') != 2 or rules.count('["true"]') != 2 or "events:source" not in rules or "events:detail-type" not in rules:
        raise AssertionError("neon1-chat's Terraform role may make a schedule, never a rule that listens for events")
    if '"events:TargetArn"' not in targets or 'function:${local.chat_prefix}"]' not in targets:
        raise AssertionError("neon1-chat's schedules may call Neo's function only")
    if policy.count('"events:PutRule"') != 1 or policy.count('"events:PutTargets"') != 1:
        raise AssertionError("neon1-chat's Terraform role has one way to make a schedule")


# Fail when standby request errors are reported as an off or already-off state.
def check_standby_errors(root: Path) -> None:
    with tempfile.TemporaryDirectory() as directory:
        mock = Path(directory) / "aws"
        mock.write_text(
            "#!/bin/sh\n"
            'case "$1 $2" in\n'
            '  "cloudfront list-key-value-stores") echo arn:store ;;\n'
            '  "cloudfront-keyvaluestore describe-key-value-store") echo etag ;;\n'
            '  "cloudfront-keyvaluestore get-key"|"cloudfront-keyvaluestore delete-key")\n'
            '    if [ "$AWS_MOCK_MODE" = missing ]; then echo "ResourceNotFoundException: key missing" >&2; exit 1; fi\n'
            '    if [ "$AWS_MOCK_MODE" = denied ]; then echo "AccessDeniedException: request denied" >&2; exit 1; fi\n'
            '    echo on ;;\n'
            '  *) exit 2 ;;\n'
            'esac\n'
        )
        mock.chmod(0o755)
        env = {**os.environ, "PATH": f"{directory}:{os.environ['PATH']}"}
        script = root / "scripts" / "standby.sh"

        for action in ("status", "off"):
            result = subprocess.run(
                [str(script), action], env={**env, "AWS_MOCK_MODE": "denied"},
                capture_output=True, text=True, check=False,
            )
            if result.returncode == 0 or "AccessDeniedException" not in result.stderr:
                raise AssertionError(f"standby {action} must fail on AWS request errors")

        status = subprocess.run(
            [str(script), "status"], env={**env, "AWS_MOCK_MODE": "missing"},
            capture_output=True, text=True, check=False,
        )
        if status.returncode != 0 or "standby off" not in status.stdout:
            raise AssertionError("standby status must report a missing key as off")
        off = subprocess.run(
            [str(script), "off"], env={**env, "AWS_MOCK_MODE": "missing"},
            capture_output=True, text=True, check=False,
        )
        if off.returncode != 0 or "standby already off" not in off.stdout:
            raise AssertionError("standby off must accept a missing key")


# Report both source checks only after every guard has passed.
def main() -> int:
    """Run both checks on the github stack and report success only after every guard passes."""
    root = Path(__file__).resolve().parents[1]
    source = "\n".join(path.read_text() for path in (root / "github").glob("*.tf"))
    boundaries = (root / "github" / "boundaries.tf").read_text()
    check_trust(source)
    check_release(*((root / ".github" / "workflows" / name).read_text() for name in ("terraform.yml", "deploy.yml")))
    check_boundaries(boundaries)
    check_parameter_reads(source)
    check_plan_denies(source)
    planned = [path.parent for path in root.glob("*/versions.tf") if path.parent.name != "backup-account"]
    check_plan_functions(source, ["\n".join(path.read_text() for path in stack.glob("*.tf")) for stack in planned])
    check_function_exposure(source)
    check_portal_worker(source)
    check_bright_portal(source)
    check_chat_schedules(source)
    check_standby_errors(root)
    check_prod_ceiling(boundaries)
    check_deploy_reach(source)
    check_dev_ceilings(source)
    module = root / "github" / "modules" / "app-deploy"
    check_app_deploys((module / "main.tf").read_text(), (module / "variables.tf").read_text(), (root / "github" / "apps.tf").read_text())
    check_attached_policies((root / "account" / "sso.tf").read_text())
    print("IAM trust and boundary source checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
