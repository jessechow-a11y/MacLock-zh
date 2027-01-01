#!/usr/bin/env python3
"""Generate Localizable.xcstrings and .strings files from the translation table."""

from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# English source strings are the localization keys. Keep them identical to the
# strings used in Swift so upstream merges stay reviewable.
TRANSLATIONS: dict[str, str] = {
    "MacLock": "MacLock",
    "Devices…": "设备…",
    "Check for Updates": "检查更新",
    "A lock is in progress. Updates, uninstalling, and resetting are unavailable until the timer ends.": "计时正在进行。结束前不能检查更新、卸载应用、删除辅助程序或重置。计时结束后会自动解除。",
    "Put deliberate distance between you and a distraction.": "先给自己留出一段距离，别被眼前的事情带走。",
    "MacLock is a self-boundary, not a security boundary. Safe Mode, another administrator account, or removing the app can bypass it.": "MacLock 是给自己用的约束，不是防破解的安全锁。计时进行中，普通删除会被暂时拦住。进入安全模式、换一个管理员账户，或用管理员命令解除保护后，仍可能绕过它。",
    "Entire Mac": "整台 Mac",
    "Selected apps": "指定应用",
    "Lock mode": "锁定方式",
    "Lock selected Macs?": "现在锁定选中的 Mac？",
    "Cancel": "取消",
    "Lock": "锁定",
    "Selected Macs will lock until %@. Background work will continue. After locking starts, you cannot end it early in MacLock.": "选中的 Mac 会一直锁定到 %@。后台任务会继续运行。锁定开始后，无法在 MacLock 里提前结束。",
    "Schedule selected Macs?": "预约锁定选中的 Mac？",
    "Schedule": "预约",
    "This schedule cannot be changed or cancelled after confirmation. The lock will start automatically at the chosen time, and once it starts you cannot end it early in MacLock.": "确认后，这次预约就不能再修改，也不能取消。到了设定时间会自动开始锁定。锁定开始后，无法在 MacLock 里提前结束。",
    "You can change or cancel this schedule until 30 minutes before it starts. After the lock starts, you cannot end it early in MacLock.": "开始前 30 分钟，你还可以修改或取消这次预约。一旦开始锁定，就无法在 MacLock 里提前结束。",
    "Selected Macs will lock at %@ until %@. %@": "选中的 Mac 会在 %@ 开始锁定，一直持续到 %@。%@",
    "Block Tor access?": "现在屏蔽 Tor？",
    "Block Tor": "屏蔽 Tor",
    "Tor will be blocked on selected Macs until %@. This cannot be cancelled in MacLock.": "选中的 Mac 会一直屏蔽 Tor，直到 %@。开始后无法在 MacLock 里取消，也无法提前结束。",
    "Block selected apps?": "现在屏蔽选中的应用？",
    "Block Apps": "屏蔽应用",
    "Schedule Block": "预约屏蔽",
    "Selected apps will close from %@ until %@. Save work first. Once the block starts, it cannot be cancelled or ended early in MacLock.": "选中的应用会从 %@ 起被关闭，一直持续到 %@。请先保存工作。屏蔽开始后，无法在 MacLock 里取消，也无法提前结束。",
    "App block starts %@": "应用屏蔽将在 %@ 开始",
    "Ends %@": "结束时间：%@",
    "Cancel scheduled block": "取消预约屏蔽",
    "App block active": "应用屏蔽进行中",
    "Block ends": "屏蔽结束",
    "Enter 1 minute to %d days": "请输入 1 分钟到 %d 天",
    "Block Selected Apps Now": "立即屏蔽选中的应用",
    "Or lock after a delay": "或者延后开始",
    "Block starts": "屏蔽开始",
    "Schedule Selected Apps": "预约屏蔽选中的应用",
    "If a selected-app lock is running when you add an app, MacLock will close it immediately. Save your work first.": "如果正在屏蔽应用，新加进来的应用会被立刻关闭。请先保存工作。",
    "Mac lock active": "Mac 锁定进行中",
    "Unlocks": "解锁时间",
    "Lock on": "锁定这些设备",
    "Lock Mac Now": "立即锁定 Mac",
    "Locks": "开始锁定",
    "Schedule Mac Lock": "预约锁定 Mac",
    "Mac lock scheduled": "已预约锁定 Mac",
    "Starts in %@": "还有 %@ 开始",
    "Starts %@ · Ends %@": "开始：%@ · 结束：%@",
    "Changes close %@.": "到 %@ 之后就不能再修改。",
    "Lock duration": "锁定时长",
    "Delay from now": "从现在起延后",
    "Update schedule": "更新预约",
    "Edit schedule": "修改预约",
    "Cancel schedule": "取消预约",
    "This schedule can no longer be changed or cancelled in MacLock. The lock will start automatically, and once it starts you cannot end it early.": "这次预约已经不能在 MacLock 里修改或取消。到点会自动开始锁定，开始后无法提前结束。",
    "Last confirmed remote schedules": "上次已确认的远程预约",
    "Edit": "编辑",
    "Tor block active": "Tor 屏蔽进行中",
    "Tor Browser and processes named tor or arti are stopped continuously. Brave remains usable, but its Tor mode is disabled.": "Tor 浏览器，以及名为 tor 或 arti 的进程，会被持续关闭。Brave 仍可使用，但它的 Tor 模式会被关掉。",
    "Enter 1 minute to 999 days": "请输入 1 分钟到 999 天",
    "Block Tor on": "在这些设备上屏蔽 Tor",
    "Block Tor Now": "立即屏蔽 Tor",
    "This affects Tor independently of the Mac lock. Once started, MacLock provides no cancel or shorten control.": "屏蔽 Tor 和锁定 Mac 互不影响。一旦开始，MacLock 里不能取消，也不能缩短时间。",
    "Tor access": "Tor 访问",
    "Accessibility permission is required": "需要打开辅助功能权限",
    "Grant Access": "去授权",
    "Custom": "自定义",
    "Days": "天",
    "Hours": "小时",
    "Minutes": "分钟",
    "days": "天",
    "hours": "小时",
    "min": "分钟",
    "%d minutes": "%d 分钟",
    "%d hours": "%d 小时",
    "%d days": "%d 天",
    "15 minutes": "15 分钟",
    "1 hour": "1 小时",
    "1 day": "1 天",
    "7 days": "7 天",
    "30 days": "30 天",
    "%d day %02d hours %02d minutes %02d seconds": "%d 天 %02d 小时 %02d 分钟 %02d 秒",
    "%d days %02d hours %02d minutes %02d seconds": "%d 天 %02d 小时 %02d 分钟 %02d 秒",
    "%02d hours %02d minutes %02d seconds": "%02d 小时 %02d 分钟 %02d 秒",
    "No applications selected": "还没有选择应用",
    "Application": "应用",
    "Action": "操作",
    "Remove": "移除",
    "Remove %@": "移除 %@",
    "Until lock ends": "持续到本次结束",
    "Add Application…": "添加应用…",
    "Save your work before adding an app. MacLock will close it immediately.": "添加前请先保存工作。MacLock 会立刻关闭这个应用。",
    "Blocked applications": "要屏蔽的应用",
    "Removal takes effect when the current lock ends": "这次屏蔽结束后才会真正移除",
    "OK": "好",
    "This app stays blocked until the timer ends. It has been removed from future locks.": "这个应用会继续被屏蔽，直到当前计时结束。它已经从以后的屏蔽名单里去掉了。",
    "Future locks only": "仅用于以后的屏蔽",
    "Devices": "设备",
    "Done": "完成",
    "Add Macs that have MacLock installed. SSH must work without a password prompt, and the account must be signed in on that Mac.": "添加已经装好 MacLock 的 Mac。SSH 必须能免密码登录，而且那台 Mac 上要有账户处于已登录状态。",
    "Test": "测试",
    "Cancel its scheduled lock before editing or removing this device.": "请先取消这台设备上的预约锁定，再编辑或移除它。",
    "Add a Mac": "添加 Mac",
    "Edit Mac": "编辑 Mac",
    "Name, such as MacBook Pro": "名称，例如 MacBook Pro",
    "Tailscale hostname": "Tailscale 主机名",
    "SSH username": "SSH 用户名",
    "Add device": "添加设备",
    "Save changes": "保存修改",
    "Cancel edit": "取消编辑",
    "Cancel its scheduled lock before changing this device.": "请先取消这台设备上的预约锁定，再修改它。",
    "Checking…": "正在检查…",
    "MacLock answered from this account.": "这台 Mac 上的 MacLock 已正常应答。",
    "This Mac": "这台 Mac",
    "Accepted": "已接受",
    "accepted": "已接受",
    "deadline mismatch": "结束时间不一致",
    "Already active through a later deadline": "已经在锁定中，并且结束时间更晚",
    "%@: accepted%@": "%@：已接受%@",
    "%@: %@": "%@：%@",
    "This Mac: accepted": "这台 Mac：已接受",
    "This Mac: %@": "这台 Mac：%@",
    "MacLock needs Accessibility permission to invoke the macOS Lock Screen command.": "MacLock 需要辅助功能权限，才能执行系统的锁定屏幕操作。",
    "MacLock could not create the keyboard event needed to lock the screen.": "MacLock 没能发出锁定屏幕所需的按键操作。",
    "MacLock could not keep the Mac awake (IOKit error %d).": "MacLock 没能让 Mac 保持唤醒（IOKit 错误 %d）。",
    "Approve MacLock under System Settings → General → Login Items, then try again.": "请打开「系统设置 → 通用 → 登录项与扩展」，允许 MacLock 在后台运行，然后再试一次。",
    "MacLock is updating its background helper. Try again in a moment.": "MacLock 正在更新后台辅助程序，请稍后再试。",
    "MacLock could not prepare its background helper. Keep MacLock open during a timer. %@": "MacLock 没能准备好后台辅助程序。计时期间请保持 MacLock 打开。%@",
    "MacLock timer is active": "MacLock 计时进行中",
    "Choose at least one minute.": "请至少设置 1 分钟。",
    "Choose no more than %d days.": "最长不能超过 %d 天。",
    "The confirmed lock time has already passed. Choose a duration again.": "刚才确认的锁定时间已经过去了。请重新选择时长。",
    "This Mac lock can no longer be changed. After a lock or schedule is committed, MacLock cannot end it early.": "这次 Mac 锁定已经不能再改。锁定或预约一旦确认，就不能在 MacLock 里提前结束。",
    "The confirmed start time has passed. Choose a delay again.": "刚才确认的开始时间已经过去了。请重新选择延后时间。",
    "Choose a macOS application with a bundle identifier.": "请选择一个带有标识符的 macOS 应用。",
    "MacLock cannot block itself.": "MacLock 不能屏蔽自己。",
    "Choose at least one application.": "请至少选择一个应用。",
    "The current app block must finish before another begins.": "当前的应用屏蔽还没结束，结束后才能开始下一次。",
    "Choose a start time in the next %d days.": "请选择未来 %d 天内的开始时间。",
    "Only a block that has not started can be cancelled.": "只有还没开始的屏蔽可以取消。已经开始后无法提前结束。",
    "App blocking is available only in the direct-download edition.": "应用屏蔽只在直接下载的版本里可用。",
    "Could not close a selected app. Check its permissions or quit it manually. MacLock will keep trying.": "没能关闭某个选中的应用。请检查它的权限，或手动退出它。MacLock 会继续尝试关闭。",
    "Choose no more than 999 days.": "最长不能超过 999 天。",
    "The confirmed Tor lock time has already passed. Choose a duration again.": "刚才确认的 Tor 屏蔽时间已经过去了。请重新选择时长。",
    "An active Tor block cannot be changed or shortened.": "正在进行的 Tor 屏蔽不能修改，也不能缩短。",
    "Enter a device name (up to 60 characters).": "请输入设备名称，最多 60 个字符。",
    "Enter a Tailscale host name or IP address.": "请输入 Tailscale 主机名或 IP 地址。",
    "Enter the macOS account name used by SSH.": "请输入这台 Mac 上用于 SSH 的账户名。",
    "The lock request is missing a required time.": "锁定请求缺少必要的时间。",
    "The lock request is too old. Try again.": "锁定请求已经过期，请再试一次。",
    "Tor blocking is unavailable in this installation.": "当前安装的版本不能屏蔽 Tor。",
    "The remote Mac returned an invalid response.": "远程 Mac 返回了无效结果。",
    "The remote Mac did not answer within 30 seconds. Its lock state may have changed.": "远程 Mac 在 30 秒内没有应答。它的锁定状态可能已经变了。",
    "The SSH output could not be read.": "没能读取 SSH 返回的内容。",
    "The remote Mac returned too much output.": "远程 Mac 返回的内容太多。",
    "SSH exited with status %d.": "SSH 退出，状态码 %d。",
    "Usage: MacLockControl apply < request.json": "用法：MacLockControl apply < request.json",
    "The request is too large.": "请求内容太大。",
    "MacLock could not open in this user session.": "无法在当前用户会话中打开 MacLock。",
    "MacLock did not answer within 15 seconds.": "MacLock 在 15 秒内没有应答。",
    "Checking for updates…": "正在检查更新…",
    "You are using the latest version (%@).": "当前已是最新版本（%@）。",
    "Update available": "发现新版本",
    "MacLock-zh %@ is available. You are using %@.\n\n%@": "MacLock-zh %@ 可以下载。你现在用的是 %@。\n\n%@",
    "Download": "下载",
    "Later": "稍后",
    "Downloading update…": "正在下载更新…",
    "The update was downloaded and opened. Drag the new MacLock into the Applications folder and replace the old version.": "新版本已经下载并打开。请把新的 MacLock 拖进「应用程序」文件夹，替换旧版本。",
    "Could not check for updates. %@": "无法检查更新。%@",
    "Could not download the update. %@": "无法下载更新。%@",
    "No published MacLock-zh release was found.": "还没有找到已发布的 MacLock-zh 版本。",
    "The latest release does not include a disk image.": "最新发布里没有安装镜像。",
    "About MacLock": "关于 MacLock",
    "Services": "服务",
    "Hide MacLock": "隐藏 MacLock",
    "Hide Others": "隐藏其他",
    "Show All": "全部显示",
    "Quit MacLock": "退出 MacLock",
    "A block is in progress. MacLock cannot quit until the timer ends.": "屏蔽进行中，结束前不能退出",
    "Selected apps stay blocked until the end time, even if this window is closed.": "就算关掉窗口，指定应用也会继续被屏蔽，直到结束时间。",
    "File": "文件",
    "Close": "关闭",
    "Close Window": "关闭窗口",
    "Edit": "编辑",
    "Undo": "撤销",
    "Redo": "重做",
    "Cut": "剪切",
    "Copy": "拷贝",
    "Paste": "粘贴",
    "Paste and Match Style": "粘贴并匹配样式",
    "Delete": "删除",
    "Select All": "全选",
    "Window": "窗口",
    "Minimize": "最小化",
    "Zoom": "缩放",
    "Bring All to Front": "全部置于前面",
    "Help": "帮助",
    "View": "显示",
}


def escape_strings(value: str) -> str:
    return (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
    )


def write_strings(path: Path, language: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = [f"/* {language} */", ""]
    for key, zh in TRANSLATIONS.items():
        value = key if language == "en" else zh
        lines.append(f'"{escape_strings(key)}" = "{escape_strings(value)}";')
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_xcstrings(path: Path) -> None:
    strings = {}
    for key, zh in TRANSLATIONS.items():
        strings[key] = {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": key}},
                "zh-Hans": {"stringUnit": {"state": "translated", "value": zh}},
            }
        }
    payload = {
        "sourceLanguage": "en",
        "strings": strings,
        "version": "1.0",
    }
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    write_xcstrings(ROOT / "Resources" / "Localizable.xcstrings")
    write_strings(ROOT / "Sources" / "MacLockCore" / "en.lproj" / "Localizable.strings", "en")
    write_strings(ROOT / "Sources" / "MacLockCore" / "zh-Hans.lproj" / "Localizable.strings", "zh-Hans")
    write_strings(ROOT / "Resources" / "en.lproj" / "Localizable.strings", "en")
    write_strings(ROOT / "Resources" / "zh-Hans.lproj" / "Localizable.strings", "zh-Hans")
    print(f"Wrote {len(TRANSLATIONS)} localized strings")


if __name__ == "__main__":
    main()
