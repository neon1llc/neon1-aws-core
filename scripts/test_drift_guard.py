#!/usr/bin/env python3

# scripts/test_drift_guard.py - Checks in source that no role GitHub can use reaches the daily check (account/drift.tf), without AWS credentials.
# Usage: python3 scripts/test_drift_guard.py

import fnmatch
from pathlib import Path
import re
import sys

# What must stay out of GitHub's reach: the daily check (account/drift.tf), whose own role reads the products' states, and what it keeps.
DRIFT = [
    "arn:aws:lambda:us-east-1:ACCOUNT:function:neon1-drift", "arn:aws:iam::ACCOUNT:role/neon1-drift",
    "arn:aws:s3:::neon1-tfstate/drift/memory.json", "arn:aws:events:us-east-1:ACCOUNT:rule/neon1-drift",
]
# On every resource, a statement may only read, and never by these, which show a function's settings, a stored object, or a log
STAR_READS = re.compile(r"^[a-z0-9-]+:(Get|List|Describe|Head|View|GET|BatchGet|Lookup|Check|Validate|Simulate)")
STAR_NEVER = ("s3:GetObject", "s3:GetObjectVersion", "lambda:GetFunction", "lambda:GetFunctionConfiguration", "logs:GetLogEvents", "logs:FilterLogEvents")


# The one list the source can't spell out where it's used: an app's extra statements, each checked where github/apps.tf writes it
UNNAMED = ("statement.value.resources",)


def spelled(resource: str) -> str:
    """A resource as AWS would see it, with a name Terraform fills in standing as NAME."""
    for name, value in (("local.state_arn", "arn:aws:s3:::neon1-tfstate"), ("var.state_bucket", "neon1-tfstate"), ("local.regional", "us-east-1:ACCOUNT"), ("local.account", "ACCOUNT"), ("var.account", "ACCOUNT")):
        resource = resource.replace("${" + name + "}", value)
    return re.sub(r"\$\{[^}]*\}", "NAME", resource)


def closing(source: str, at: int, step: int) -> int:
    """Return where the bracket around a position ends (step 1) or starts (step -1). A template's own braces are in pairs."""
    depth = 0
    opens, closes = ("{[(", "}])") if step == 1 else ("}])", "{[(")
    while 0 <= at < len(source):
        depth += (source[at] in opens) - (source[at] in closes)
        if depth < 0:
            return at
        at += step
    return max(0, min(at, len(source)))


def expression(source: str, at: int) -> str:
    """Return the Terraform expression starting at a position: to the first comma or line end outside its brackets."""
    end = at
    while end < len(source) and source[end] not in ",\n})]":
        end = closing(source, end + 1, 1) + 1 if source[end] in "{[(" else end + 1
    return source[at:end].strip()


def named(text: str, source: str, depth: int = 0) -> list[str]:
    """Return the quoted strings in an expression, following each local that stands on its own to that local's text."""
    found = re.findall(r'"([^"]+)"', text)
    for name in sorted(set(re.findall(r"(?<![\w{])local\.(\w+)", text))):
        meant = [expression(source, one.end()) for one in re.finditer(rf"\n\s*{name}\s*=\s*", source)]
        if not meant or depth > 5:
            raise AssertionError(f"can't tell what local.{name} covers")
        for value in meant:
            found += named(value, source, depth + 1)
    return found


# Fail when a role GitHub can use reaches the daily check: to run it, change it, hand its role to something else, or read its memory.
def check_drift_apart(source: str) -> None:
    if "drift" in source.replace('"neon1-drift",', "", 1):
        raise AssertionError("only the plan role's list of functions may name the daily check")
    # Notes can hold a lone bracket or quote
    source = re.sub(r"(?m)^\s*#.*$", "", source)
    for found in re.finditer(r"(?<![\w.])(not_)?resources\s*=\s*", source):
        block = source[closing(source, found.start(), -1):closing(source, found.start(), 1)]
        if re.search(r'effect\s*=\s*"Deny"', block):
            continue
        wanted = re.search(r"(?<![\w.])actions\s*=\s*", block)
        if found.group(1) or not wanted:
            raise AssertionError("a GitHub role may be allowed only what is named, never all but a few")
        covers = expression(source, found.end())
        if covers in UNNAMED:
            continue
        actions, resources = named(expression(block, wanted.end()), source), named(covers, source)
        # What AWS itself names, such as one bucket or pool, is never a pattern
        aws_names = re.search(r"(?<![\w.])(data\.)?aws_\w+\.", covers) and "var." not in covers
        near = [one for one in actions if re.match(r"\*|(lambda|iam|events|s3|logs):", one) and one != "s3:ListBucket"]
        if not actions or near and not (resources or aws_names):
            raise AssertionError(f"can't tell what a GitHub role's statement covers ({covers})")
        # A queue link's own name is random, so the function it feeds is what limits it
        fed = re.search(r'"lambda:FunctionArn"\s*\n\s*values\s*=\s*(\[[^\]]*\])', block)
        if resources == ["*"] and fed:
            resources = re.findall(r'"([^"]+)"', fed.group(1))
        for resource in map(spelled, resources):
            if resource == "*":
                loose = [one for one in actions if one == "*" or any(fnmatch.fnmatchcase(never, one) for never in STAR_NEVER) or re.match(r"(lambda|iam|s3|events):", one) and not STAR_READS.match(one)]
                if loose:
                    raise AssertionError(f"a GitHub role's statement covers the daily check ({loose[0]} on everything)")
            elif any(fnmatch.fnmatchcase(target, resource) for target in DRIFT):
                raise AssertionError(f"a GitHub role's statement covers the daily check ({resource})")


# The guard above has to refuse each way in, or it says nothing
def check_drift_guard() -> None:
    for action, resource in (
        ("s3:GetObject", "${local.state_arn}/*"), ("s3:GetObject", "arn:aws:s3:::${var.state_bucket}/*"), ("s3:PutObject", "${local.state_arn}/*.json"),
        ("lambda:InvokeFunction", "*"), ("iam:PassRole", "*"), ("lambda:*", "*"), ("lambda:UpdateFunctionCode", "arn:aws:lambda:us-east-1:${local.account}:function:neon1-d*"),
        ("lambda:*", "arn:aws:lambda:us-east-1:${local.account}:function:neon1*"), ("iam:PassRole", "arn:aws:iam::${local.account}:role/neon1*"), ("events:PutRule", "*"),
        ("lambda:GetFunction*", "*"), ("s3:GetObject*", "*"), ("lambda:Get*", "*"),
    ):
        try:
            check_drift_apart(f'data "aws_iam_policy_document" "x" {{\n  statement {{\n    actions   = ["{action}"]\n    resources = ["{resource}"]\n  }}\n}}\n')
        except AssertionError:
            continue
        raise AssertionError(f"check_drift_apart lets {action} on {resource} through")
    for ways in ('resources = local.wide', 'resources = concat(local.wide, ["arn:aws:s3:::x"])', 'not_resources = ["arn:aws:s3:::x"]', "resources = local.unknown", "resources = var.unknown"):
        try:
            check_drift_apart(f'locals {{\n  wide = ["arn:aws:lambda:us-east-1:${{local.account}}:function:*"]\n}}\ndata "aws_iam_policy_document" "x" {{\n  statement {{\n    actions = ["lambda:InvokeFunction"]\n    {ways}\n  }}\n}}\n')
        except AssertionError:
            continue
        raise AssertionError(f"check_drift_apart lets {ways} through")


def main() -> int:
    """Check every statement of the github stack, after proving the guard refuses each way in."""
    github = Path(__file__).resolve().parents[1] / "github"
    check_drift_guard()
    check_drift_apart("\n".join(path.read_text() for path in [*sorted(github.glob("*.tf")), github / "modules" / "app-deploy" / "main.tf"]))
    print("no GitHub role reaches the daily check")
    return 0


if __name__ == "__main__":
    sys.exit(main())
