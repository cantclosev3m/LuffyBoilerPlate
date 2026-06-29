--!strict
-- Shared type definitions for the debug inspector system.

export type UpdateMode = "event" | "continuous"

export type DebugField = {
	Name: string,
	Value: string,
	Category: string?,
	-- "continuous" fields update on a timer (position, distance).
	-- "event" fields only update when Changed fires.
	UpdateMode: UpdateMode?,
}

export type DebugProvider = {
	GetDebugFields: () -> { DebugField },
	Changed: any, -- Signal — fire this whenever any field value changes
}

return {}
