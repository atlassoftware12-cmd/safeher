"""Allow the 'timer' SOS trigger (check-in timer ran out).

Revision ID: c8d2e3f4a5b6
Revises: b7c1d2e3f4a5
"""
from typing import Sequence, Union

from alembic import op

revision: str = "c8d2e3f4a5b6"
down_revision: Union[str, Sequence[str], None] = "b7c1d2e3f4a5"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.drop_constraint("ck_alert_trigger", "alerts", type_="check")
    op.create_check_constraint("ck_alert_trigger", "alerts", "trigger in ('button','shake','power','timer','manual')")


def downgrade() -> None:
    op.execute("update alerts set trigger = 'button' where trigger = 'timer'")
    op.drop_constraint("ck_alert_trigger", "alerts", type_="check")
    op.create_check_constraint("ck_alert_trigger", "alerts", "trigger in ('button','shake','power','manual')")
