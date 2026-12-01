#!/usr/bin/env python3
"""Query official Codex/Antigravity CLIs. Python 3.9+, no dependencies.

No credentials are read by this script. Official CLIs use their saved login
and may renew it themselves. No model turn or conversation is requested.
"""

import argparse
import asyncio
import datetime as dt
import json
import math
import os
import shutil
import signal
import sys
import tempfile


class QueryError(Exception):
    pass


def number(value):
    return (isinstance(value, (int, float)) and not isinstance(value, bool)
            and math.isfinite(value))


def reset_time(value):
    if number(value):
        try:
            return dt.datetime.fromtimestamp(value, dt.timezone.utc).astimezone().isoformat()
        except (OverflowError, OSError, ValueError):
            return None
    if isinstance(value, str):
        try:
            return dt.datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone().isoformat()
        except ValueError:
            return value
    return None


def parse_codex(data):
    if not isinstance(data, dict):
        raise QueryError("Codex 返回格式不符。")
    windows, credit_balances = [], []
    buckets = data.get("rateLimitsByLimitId")
    if not isinstance(buckets, dict) or not buckets:
        buckets = {"codex": data.get("rateLimits")}
    for group, bucket in buckets.items():
        if not isinstance(bucket, dict):
            continue
        for key in ("primary", "secondary"):
            window = bucket.get(key)
            if not isinstance(window, dict):
                continue
            used = window.get("usedPercent")
            if not number(used) or not 0 <= used <= 100:
                continue
            windows.append({
                "group": bucket.get("limitName") or group,
                "window": key,
                "window_minutes": window.get("windowDurationMins"),
                "used_percent": round(used, 2),
                "remaining_percent": round(100 - used, 2),
                "resets_at": reset_time(window.get("resetsAt")),
            })
        credits = bucket.get("credits")
        if isinstance(credits, dict):
            credit_balances.append({"group": group, **{
                k: credits[k] for k in ("hasCredits", "unlimited", "balance") if k in credits
            }})
    if isinstance(data.get("credits"), dict):
        credit_balances.append({k: data["credits"][k]
                                for k in ("hasCredits", "unlimited", "balance")
                                if k in data["credits"]})
    resets = data.get("rateLimitResetCredits")
    count = resets.get("availableCount") if isinstance(resets, dict) else None
    if not windows and not credit_balances and count is None:
        raise QueryError("Codex 未返回可识别的额度；请确认 CLI 已用 ChatGPT 登录，且版本支持该接口。")
    return {"source": "codex app-server / account/rateLimits/read", "windows": windows,
            "credits": credit_balances or None, "available_reset_count": count,
            "monetary_balance": None,
            "note": "额度百分比、credits、额度重置次数是不同指标；未返回 credits 时不推算金额余额。"}


def parse_antigravity(data):
    if not isinstance(data, dict) or data.get("status") != "SUCCESS":
        raise QueryError("Antigravity /usage 未成功；请先在 agy 中确认登录和 /usage 可用。")
    command = data.get("command")
    if not isinstance(command, dict) or command.get("name") != "usage":
        raise QueryError("Antigravity 未返回结构化 usage 命令结果；请检查 CLI 版本。")
    payload = command.get("data")
    groups = payload.get("groups", []) if isinstance(payload, dict) else []
    windows = []
    for group in groups if isinstance(groups, list) else []:
        if not isinstance(group, dict):
            continue
        buckets = group.get("buckets", [])
        for bucket in buckets if isinstance(buckets, list) else []:
            if not isinstance(bucket, dict):
                continue
            fraction = bucket.get("remaining_fraction", bucket.get("remainingFraction"))
            if not number(fraction) or not 0 <= fraction <= 1:
                continue
            windows.append({
                "group": group.get("name") or group.get("displayName") or "Antigravity",
                "window": bucket.get("window") or bucket.get("name") or bucket.get("id"),
                "used_percent": round((1 - fraction) * 100, 2),
                "remaining_percent": round(fraction * 100, 2),
                "resets_at": reset_time(bucket.get("reset_time", bucket.get("resetTime"))),
            })
    if not windows:
        raise QueryError("Antigravity 返回中没有可识别的额度窗口；没有将空结果当作余额为零。")
    return {"source": "agy --print /usage --output-format json", "windows": windows,
            "credits": None, "monetary_balance": None,
            "note": "此 /usage 结果提供模型组额度，脚本未取得金额或 AI credits 余额。"}


def executable(value):
    path = shutil.which(value)
    if not path:
        raise QueryError("找不到 CLI：%s；请安装官方 CLI 或指定完整路径。" % value)
    return os.path.abspath(path)


async def stop(process):
    # Each child has its own session, so a timeout also cleans up its helpers.
    try:
        if os.name == "posix":
            os.killpg(process.pid, signal.SIGKILL)
        elif process.returncode is None:
            process.kill()
    except ProcessLookupError:
        pass
    await process.wait()


async def launch(args, cwd):
    return await asyncio.create_subprocess_exec(
        *args, cwd=cwd, stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
        limit=4 * 1024 * 1024, start_new_session=(os.name == "posix"))


async def codex_query(path, cwd):
    process = await launch([path, "app-server", "--stdio"], cwd)
    async def send(value):
        process.stdin.write((json.dumps(value) + "\n").encode())
        await process.stdin.drain()

    async def rpc(request_id, method, params):
        await send({"id": request_id, "method": method, "params": params})
        for _ in range(512):
            line = await process.stdout.readline()
            if not line:
                raise QueryError("Codex app-server 提前退出；请检查官方 CLI 是否正常。")
            try:
                message = json.loads(line)
            except (ValueError, UnicodeDecodeError):
                continue
            if not isinstance(message, dict) or message.get("id") != request_id:
                continue
            if "error" in message:
                # Don't echo raw provider errors: they can contain private data.
                error = message["error"]
                code = error.get("code") if isinstance(error, dict) else None
                raise QueryError("Codex %s 失败（code=%s）；请确认登录或 CLI 版本。" % (method, code))
            if "result" not in message:
                raise QueryError("Codex RPC 响应缺少 result。")
            return message["result"]
        raise QueryError("Codex 通知过多，未等到查询响应。")

    try:
        await rpc(1, "initialize", {"clientInfo": {"name": "local_quota_reader", "version": "0.1.0"},
                                     "capabilities": {"experimentalApi": False}})
        await send({"method": "initialized", "params": {}})
        account = await rpc(2, "account/read", {"refreshToken": False})
        account = account.get("account") if isinstance(account, dict) else None
        if not isinstance(account, dict) or account.get("type") != "chatgpt":
            raise QueryError("Codex CLI 没有 ChatGPT 登录；API key 登录不能代替套餐额度查询。")
        result = parse_codex(await rpc(3, "account/rateLimits/read", {}))
        after = await rpc(4, "account/read", {"refreshToken": False})
        if not isinstance(after, dict) or after.get("account") != account:
            raise QueryError("查询期间 Codex 登录身份发生变化，请重新运行。")
        result["plan"] = account.get("planType")
        return result
    finally:
        await stop(process)


async def antigravity_query(path, cwd, timeout):
    process = await launch([path, "--print", "/usage", "--output-format", "json",
                            "--print-timeout", "%ss" % max(1, int(timeout - 2))], cwd)
    try:
        # EOF on stdin; the script cannot answer an interactive login prompt.
        stdout, _ = await process.communicate()
        if process.returncode:
            raise QueryError("agy /usage 退出码 %s；请先手动运行 agy 确认登录及命令支持。" % process.returncode)
        if len(stdout) > 4 * 1024 * 1024:
            raise QueryError("Antigravity 响应过大。")
        try:
            data = json.loads(stdout)
        except (ValueError, UnicodeDecodeError):
            raise QueryError("agy 没有返回纯 JSON；请确认版本支持 --print /usage --output-format json。")
        return parse_antigravity(data)
    finally:
        await stop(process)


async def run_one(name, path, cwd, timeout):
    try:
        path = executable(path)
        task = codex_query(path, cwd) if name == "codex" else antigravity_query(path, cwd, timeout)
        result = await asyncio.wait_for(task, timeout)
        return name, {"ok": True, **result}
    except asyncio.TimeoutError:
        error = "查询超过 %s 秒，已结束脚本启动的 CLI 进程；请检查登录和网络。" % timeout
    except QueryError as exc:
        error = str(exc)
    except (OSError, ValueError, RuntimeError):
        error = "无法启动 CLI 或读取响应；请检查路径、权限及 CLI 版本。"
    return name, {"ok": False, "error": error}


async def collect(args):
    # Avoid loading project instructions from the directory where user runs us.
    with tempfile.TemporaryDirectory(prefix="ai-quota-") as cwd:
        names = [args.only] if args.only else ["codex", "antigravity"]
        pairs = await asyncio.gather(*(run_one(name, args.codex if name == "codex" else args.agy,
                                              cwd, args.timeout) for name in names))
    return {"queried_at": dt.datetime.now().astimezone().isoformat(), "providers": dict(pairs)}


def display(report):
    print("查询时间：", report["queried_at"])
    for name, result in report["providers"].items():
        print("\n%s" % name.upper())
        if not result["ok"]:
            print("  失败：", result["error"])
            continue
        if result.get("plan"):
            print("  套餐：", result["plan"])
        for window in result["windows"]:
            label = str(window.get("window") or "额度窗口")
            if number(window.get("window_minutes")):
                label += "（%s 分钟）" % window["window_minutes"]
            print("  %s / %s：已用 %.2f%%，剩余 %.2f%%，重置 %s" % (
                window["group"], label, window["used_percent"], window["remaining_percent"],
                window["resets_at"] or "未提供"))
        if result.get("credits") is not None:
            print("  服务返回的 credits：", json.dumps(result["credits"], ensure_ascii=False))
        if result.get("available_reset_count") is not None:
            print("  可用额度重置次数：", result["available_reset_count"])
        print("  说明：", result["note"])


def main():
    parser = argparse.ArgumentParser(description="通过官方 CLI 查询 Codex / Antigravity 额度；不直接读取凭据。")
    parser.add_argument("--json", action="store_true", help="输出规范化 JSON")
    parser.add_argument("--only", choices=["codex", "antigravity"], help="只查询一个服务")
    parser.add_argument("--codex", default="codex", help="Codex CLI 路径（默认从 PATH 查找）")
    parser.add_argument("--agy", default="agy", help="Antigravity CLI 路径（默认从 PATH 查找）")
    parser.add_argument("--timeout", type=float, default=40, help="每个服务超时秒数，默认 40")
    args = parser.parse_args()
    if not math.isfinite(args.timeout) or not 3 <= args.timeout <= 300:
        parser.error("--timeout 必须在 3 到 300 秒之间")
    try:
        report = asyncio.run(collect(args))
    except KeyboardInterrupt:
        return 130
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False))
    else:
        display(report)
    return 0 if all(x["ok"] for x in report["providers"].values()) else 1


if __name__ == "__main__":
    sys.exit(main())
