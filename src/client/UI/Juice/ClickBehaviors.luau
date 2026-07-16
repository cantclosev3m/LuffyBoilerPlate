--!strict
-- Named toggle-behavior registry - distinct from ClickAnimation (which is purely visual
-- juice). A ClickBehavior is for a button whose click flips a persistent boolean, e.g. a
-- settings switch or a mode toggle. Unlike Hover/Click animations there's no default: most
-- buttons don't have one, and the ClickBehavior attribute is simply absent for them.
--
-- Same rule as Juice/Popups (see Juice/init.luau's header): Toggle should call into a
-- Controller's function to actually change/persist game state, never fire a Remote or hit
-- a DataStore itself. This registry is presentation wiring, not a place for state.

export type ClickBehaviorDef = {
	Initialize: (button: GuiButton) -> (),
	Toggle: (button: GuiButton, state: boolean) -> (),
}

local defs: { [string]: ClickBehaviorDef } = {}

local function register(name: string, def: ClickBehaviorDef)
	defs[name] = def
end

local function get(name: string?): ClickBehaviorDef?
	if not name then
		return nil
	end
	return defs[name]
end

return {
	Register = register,
	Get = get,
}
