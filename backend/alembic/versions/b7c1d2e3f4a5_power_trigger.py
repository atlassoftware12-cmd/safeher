"""Allow the 'power' SOS trigger (power button pressed 4 times).

Revision ID: b7c1d2e3f4a5
Revises: 86839bbc767d
"""
from typing import Sequence, Union

from alembic import op

revision: str = "b7c1d2e3f4a5"
down_revision: Union[str, Sequence[str], None] = "86839bbc767d"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.drop_constraint("ck_alert_trigger", "alerts", type_="check")
    op.create_check_constraint("ck_alert_trigger", "alerts", "trigger in ('button','shake','power','manual')")


def downgrade() -> None:
    op.execute("update alerts set trigger = 'button' where trigger = 'power'")
    op.drop_constraint("ck_alert_trigger", "alerts", type_="check")
    op.create_check_constraint("ck_alert_trigger", "alerts", "trigger in ('button','shake','manual')")
