local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Ripple = require(ReplicatedStorage.Packages.Ripple)

export type Motion<T> = Ripple.Motion<T>
export type MotionState = Ripple.MotionState
export type MotionSolver = Ripple.MotionSolver
export type MotionGoal = Ripple.MotionGoal

export type TweenOptions = Ripple.TweenOptions
export type SpringOptions = Ripple.SpringOptions
export type LinearOptions = Ripple.LinearOptions

return Ripple
