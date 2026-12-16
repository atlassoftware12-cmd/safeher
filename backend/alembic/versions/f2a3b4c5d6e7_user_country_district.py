"""User country and district.

Revision ID: f2a3b4c5d6e7
Revises: e1f2a3b4c5d6
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "f2a3b4c5d6e7"
down_revision: Union[str, Sequence[str], None] = "e1f2a3b4c5d6"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("users", sa.Column("country", sa.String(length=2), server_default="NP", nullable=False))
    op.add_column("users", sa.Column("district", sa.String(length=60), nullable=True))


def downgrade() -> None:
    op.drop_column("users", "district")
    op.drop_column("users", "country")
