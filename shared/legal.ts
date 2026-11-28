// Who runs this forum's copy of the app and how to reach them, shown on /privacy, /terms and /support.
// Set FORUM_MODERATOR_NAME and FORUM_CONTACT_EMAIL (server only).
export const OPERATOR = process.env.FORUM_MODERATOR_NAME?.trim() || "the forum's moderator";
export const CONTACT_EMAIL = process.env.FORUM_CONTACT_EMAIL?.trim() || "the moderator";
export const LEGAL_UPDATED = "28 November 2026";
