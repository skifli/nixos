"""Read-only, paginated Anki review history for Revix."""

from typing import Annotated, Any

from pydantic import Field

from ....tool_decorator import Tool
from ....handler_wrappers import HandlerError, get_col


_MAX_LIMIT = 500


@Tool(
    "get_review_history",
    "Read dated review-log rows from this local Anki collection. Returns stable revlog IDs for incremental sync and cross-device deduplication. Does not change the collection.",
    title="Get Review History",
)
def get_review_history(
    after_id: Annotated[int, Field(description="Return rows with Anki review ID greater than this value; use 0 for the start")]=0,
    limit: Annotated[int, Field(description="Maximum rows to return (1–500)")]=500,
) -> dict[str, Any]:
    if after_id < 0:
        raise HandlerError("after_id cannot be negative", code="validation_error")
    if limit < 1 or limit > _MAX_LIMIT:
        raise HandlerError(f"limit must be between 1 and {_MAX_LIMIT}", code="validation_error")

    col = get_col()
    rows = col.db.all(
        "SELECT id, cid, ease, ivl, lastIvl, time, type FROM revlog WHERE id > ? ORDER BY id ASC LIMIT ?",
        after_id,
        limit,
    )
    reviews = [
        {
            "review_id": int(row[0]),
            "card_id": int(row[1]),
            "rating": int(row[2]),
            "interval_days": int(row[3]),
            "previous_interval_days": int(row[4]),
            "duration_ms": int(row[5]),
            "review_type": int(row[6]),
            "reviewed_at_ms": int(row[0]),
        }
        for row in rows
    ]
    latest = int(col.db.scalar("SELECT COALESCE(MAX(id), 0) FROM revlog") or 0)
    return {
        "reviews": reviews,
        "count": len(reviews),
        "latest_review_id": latest,
        "has_more": len(reviews) == limit,
    }
