#!/usr/bin/env python3
"""Export ChatGPT conversation dump into topic-based Markdown files.

Input format is the ``conversations.json`` file from ChatGPT data export.
"""

from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Any


@dataclass
class Message:
    role: str
    content: str
    create_time: float | None


TOPIC_KEYWORDS: dict[str, tuple[str, ...]] = {
    "coding": (
        "python",
        "javascript",
        "typescript",
        "code",
        "bug",
        "api",
        "sql",
        "git",
        "программ",
        "код",
        "скрипт",
    ),
    "work": (
        "meeting",
        "project",
        "report",
        "client",
        "deadline",
        "задач",
        "отчет",
        "клиент",
        "проект",
    ),
    "study": (
        "learn",
        "lesson",
        "homework",
        "exam",
        "course",
        "study",
        "обуч",
        "урок",
        "экзам",
        "курс",
    ),
    "life": (
        "health",
        "travel",
        "recipe",
        "family",
        "sport",
        "путеше",
        "здоров",
        "семь",
        "рецепт",
    ),
}


def slugify(text: str, max_len: int = 80) -> str:
    text = text.lower()
    text = re.sub(r"[^\w\s-]", "", text, flags=re.UNICODE)
    text = re.sub(r"[\s_-]+", "-", text).strip("-")
    if not text:
        return "untitled"
    return text[:max_len].strip("-")


def safe_datetime(timestamp: float | None) -> str:
    if not timestamp:
        return "unknown-date"
    return datetime.fromtimestamp(timestamp).strftime("%Y-%m-%d")


def pick_text(raw_content: Any) -> str:
    if not isinstance(raw_content, dict):
        return ""
    parts = raw_content.get("parts")
    if isinstance(parts, list):
        strings = [str(p).strip() for p in parts if isinstance(p, str) and p.strip()]
        return "\n".join(strings)
    text = raw_content.get("text")
    if isinstance(text, str):
        return text.strip()
    return ""


def walk_messages(mapping: dict[str, Any]) -> list[Message]:
    out: list[Message] = []
    for node in mapping.values():
        if not isinstance(node, dict):
            continue
        message = node.get("message")
        if not isinstance(message, dict):
            continue

        author = message.get("author", {})
        role = author.get("role") if isinstance(author, dict) else None
        content = pick_text(message.get("content"))
        if role and content:
            out.append(
                Message(
                    role=str(role),
                    content=content,
                    create_time=message.get("create_time"),
                )
            )

    out.sort(key=lambda m: (m.create_time is None, m.create_time or 0))
    return out


def detect_topic(text: str) -> str:
    lower = text.lower()
    scores: dict[str, int] = {}
    for topic, keywords in TOPIC_KEYWORDS.items():
        scores[topic] = sum(lower.count(word) for word in keywords)
    best_topic = max(scores, key=scores.get)
    return best_topic if scores[best_topic] > 0 else "other"


def to_markdown(title: str, conversation_id: str, messages: list[Message]) -> str:
    lines = [f"# {title}", "", f"- Conversation ID: `{conversation_id}`", ""]
    for msg in messages:
        stamp = safe_datetime(msg.create_time)
        lines.append(f"## {msg.role} ({stamp})")
        lines.append("")
        lines.append(msg.content)
        lines.append("")
    return "\n".join(lines).strip() + "\n"


def export_conversations(input_file: Path, output_dir: Path, dry_run: bool) -> tuple[int, int]:
    data = json.loads(input_file.read_text(encoding="utf-8"))
    if not isinstance(data, list):
        raise ValueError("Expected top-level JSON array in conversations file")

    exported = 0
    skipped = 0

    for conversation in data:
        if not isinstance(conversation, dict):
            skipped += 1
            continue

        conv_id = str(conversation.get("id", "unknown-id"))
        title = str(conversation.get("title") or "Untitled chat")
        mapping = conversation.get("mapping")
        if not isinstance(mapping, dict):
            skipped += 1
            continue

        messages = walk_messages(mapping)
        if not messages:
            skipped += 1
            continue

        joined_text = "\n".join(m.content for m in messages)
        topic = detect_topic(joined_text)

        date_part = safe_datetime(messages[0].create_time)
        filename = f"{date_part}-{slugify(title)}-{slugify(conv_id, max_len=24)}.md"
        target = output_dir / topic / filename

        if dry_run:
            print(f"[DRY RUN] {target}")
            exported += 1
            continue

        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(to_markdown(title, conv_id, messages), encoding="utf-8")
        exported += 1

    return exported, skipped


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Split ChatGPT export conversations into topic folders"
    )
    parser.add_argument(
        "input",
        type=Path,
        help="Path to conversations.json from ChatGPT data export",
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=Path("chats_by_topic"),
        help="Output directory (default: ./chats_by_topic)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Only print where files would be created",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    if not args.input.exists():
        print(f"Input file not found: {args.input}")
        return 2

    try:
        exported, skipped = export_conversations(args.input, args.output, args.dry_run)
    except Exception as exc:
        print(f"Error: {exc}")
        return 1

    print(f"Done. Exported: {exported}, skipped: {skipped}")
    if not args.dry_run:
        print(f"Output directory: {args.output.resolve()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
