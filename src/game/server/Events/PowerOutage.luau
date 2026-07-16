--!strict
-- Cuts power for a duration. Timer-based; resolved automatically via ctx.resolve in EventService.
return {
	id = "PowerOutage",

	onStart = function(_ctx: { resolve: () -> () })
		-- Server-side effects: freeze any doors, disable lighting scripts, etc.
		-- The duration and resolve are handled by EventService.
	end,

	onEnd = function()
		-- Restore any server-side state changed in onStart.
	end,
}
