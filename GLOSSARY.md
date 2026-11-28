# IronPath

IronPath is a weightlifting tracker that plans workouts with an AI model and logs them against the equipment a lifter actually has.

## Language

### Weights and equipment

**Gym Profile**:
A named description of one gym: its preferred weight unit and the equipment and weights available there. Exactly one is active at a time.
_Avoid_: Gym settings, equipment settings

**Unit in effect**:
The weight unit a lifter sees and enters. During a workout it is the unit the workout was started in; otherwise it is the active Gym Profile's unit.
_Avoid_: Preferred unit, current unit, display unit

**Loadable weight**:
A total weight that can actually be set up on a given piece of equipment with what the Gym Profile says is available.
_Avoid_: Valid weight, snapped weight, available weight

**Equipment Load**:
The knowledge of which weights are loadable on each piece of equipment, how a loadable weight is made up, and how a weight is shown and read in the unit in effect.
_Avoid_: Weight validation, plate calculation, weight conversion

### Workouts

**Warm-up set**:
A preparatory set done before an exercise's working sets. It has its own rest and does not advance a superset.
_Avoid_: Warmup, prep set

**Set Logging**:
What happens when a lifter completes or un-completes a set: what is recorded, and what follows from it for rest and for supersets.
_Avoid_: Set completion handling, set tracking

**Workout History**:
The lifter's saved workouts together with what is derived from them: suggested weights, personal records and statistics.
_Avoid_: Workout data, history data

**Personal record**:
The best a lifter has done on an exercise across their Workout History, not counting deload workouts.
_Avoid_: PR (in prose), best lift, max

### Workout generation

**Agent Run**:
One workout-generation conversation with an AI model, from the lifter's request to a finished workout.
_Avoid_: Generation, agentic generation, agent loop
