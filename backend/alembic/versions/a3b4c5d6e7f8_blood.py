"""Blood requests, donor offers, and the user's blood group.

Revision ID: a3b4c5d6e7f8
Revises: f2a3b4c5d6e7
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "a3b4c5d6e7f8"
down_revision: Union[str, Sequence[str], None] = "f2a3b4c5d6e7"
branch_labels = None
depends_on = None

_BG = "in ('A+','A-','B+','B-','AB+','AB-','O+','O-')"


def upgrade() -> None:
    op.add_column("users", sa.Column("blood_group", sa.String(length=3), nullable=True))
    op.add_column("users", sa.Column("blood_donor", sa.Boolean(), server_default="false", nullable=False))
    op.create_table(
        "blood_requests",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("blood_group", sa.String(length=3), nullable=False),
        sa.Column("units", sa.Integer(), nullable=False),
        sa.Column("hospital", sa.String(length=120), nullable=False),
        sa.Column("district", sa.String(length=60), nullable=True),
        sa.Column("lat", sa.Float(), nullable=True),
        sa.Column("lng", sa.Float(), nullable=True),
        sa.Column("urgency", sa.String(length=8), nullable=False),
        sa.Column("needed_by", sa.Date(), nullable=True),
        sa.Column("note", sa.String(length=300), nullable=True),
        sa.Column("contact_phone", sa.String(length=20), nullable=False),
        sa.Column("status", sa.String(length=10), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(f"blood_group {_BG}", name="ck_blood_request_group"),
        sa.CheckConstraint("urgency in ('normal','urgent','critical')", name="ck_blood_request_urgency"),
        sa.CheckConstraint("status in ('open','fulfilled','cancelled')", name="ck_blood_request_status"),
        sa.CheckConstraint("units between 1 and 10", name="ck_blood_request_units"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_blood_requests_user_id", "blood_requests", ["user_id"])
    op.create_index("ix_blood_requests_open", "blood_requests", ["status", "expires_at"])
    op.create_table(
        "blood_offers",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("request_id", sa.Uuid(), nullable=False),
        sa.Column("donor_id", sa.Uuid(), nullable=False),
        sa.Column("donor_group", sa.String(length=3), nullable=False),
        sa.Column("status", sa.String(length=10), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("decided_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("status in ('pending','accepted','declined','withdrawn')", name="ck_blood_offer_status"),
        sa.ForeignKeyConstraint(["request_id"], ["blood_requests.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["donor_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("request_id", "donor_id", name="uq_blood_offer"),
    )
    op.create_index("ix_blood_offers_request_id", "blood_offers", ["request_id"])
    op.create_index("ix_blood_offers_donor_id", "blood_offers", ["donor_id"])


def downgrade() -> None:
    op.drop_table("blood_offers")
    op.drop_table("blood_requests")
    op.drop_column("users", "blood_donor")
    op.drop_column("users", "blood_group")
