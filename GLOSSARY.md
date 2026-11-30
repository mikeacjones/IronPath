# IronPath

IronPath is a strength training app for iPhone and Apple Watch. It builds a multi-week training plan from fixed rules, with no AI service, logs each workout against the equipment a lifter actually has, and sets the next session's targets from what was lifted.

## Language

### Weights and equipment

**Gym Profile**:
A named description of one gym: its preferred weight unit and the equipment and weights available there. Exactly one is active at a time.
_Avoid_: Gym settings, equipment settings

**Unit in effect**:
The weight unit a lifter sees and enters. For a workout it is the unit the workout was created in, even if the Gym Profile's unit changes later; otherwise it is the active Gym Profile's unit.
_Avoid_: Preferred unit, current unit, display unit

**Loadable weight**:
A total weight that can actually be set up on a given piece of equipment with what the Gym Profile says is available.
_Avoid_: Valid weight, snapped weight, available weight

**Equipment Load**:
The knowledge of which weights are loadable on each piece of equipment and how a loadable weight is made up, answered in the unit in effect.
_Avoid_: Weight validation, plate calculation, weight conversion

### Training plans

**Training Plan**:
One mesocycle built for a lifter: the weekly schedule of sessions, the exercises in each, and how sets and effort change week by week.
_Avoid_: Program, routine, generated workout

**Mesocycle**:
Several hard weeks in which weekly sets and effort rise, followed by one deload week.
_Avoid_: Block, cycle, phase

**Session**:
One planned training day in a week of the Training Plan, such as "Full Body A". A session becomes a workout when the lifter starts it.
_Avoid_: Day, planned workout

**Volume landmark**:
One of four weekly set counts for a muscle: maintenance volume (MV), minimum effective volume (MEV), maximum adaptive volume (MAV) and maximum recoverable volume (MRV). A mesocycle starts near MEV, climbs toward MAV and never passes MRV.
_Avoid_: Volume target, set quota

**Reps in reserve (RIR)**:
How many more reps a lifter could have done at the end of a set. The plan sets a target RIR for each week, falling as the mesocycle goes on.
_Avoid_: Effort level, intensity, RPE

**Deload**:
A week, or a single workout, with fewer sets and lighter loads so fatigue can clear. A deload workout does not count toward progression or personal records.
_Avoid_: Recovery week, light week, rest week

**Double progression**:
The rule for the next target on an exercise: add reps within the rep range until every working set reaches the top, then add the smallest loadable weight and return to the bottom of the range.
_Avoid_: Progressive overload (as a name for this rule), auto-progression

**Quick Workout**:
A one-off workout built for a chosen focus and time, outside the Training Plan's schedule.
_Avoid_: Ad hoc workout, generated workout

### Workouts

**Warm-up set**:
A preparatory set done before an exercise's working sets. It has its own rest and does not advance a superset.
_Avoid_: Warmup, prep set

**Set Logging**:
What happens when a lifter completes or un-completes a set: what is recorded, and what follows from it for rest and for supersets.
_Avoid_: Set completion handling, set tracking

**Workout History**:
The lifter's saved workouts together with what is derived from them: next targets, personal records and statistics.
_Avoid_: Workout data, history data

**Personal record**:
The best a lifter has done on an exercise across their Workout History, not counting deload workouts.
_Avoid_: PR (in prose), best lift, max

### Storage

**Document**:
One saved value (a workout, a Gym Profile, the user profile, a Training Plan) kept as its own record, so two devices changing different values never overwrite each other.
_Avoid_: Blob, row, entity

**Legacy data**:
What builds before the document store wrote: whole-list values in UserDefaults, the iCloud key-value store and two CloudKit records. It is imported once per install and left in place.
_Avoid_: Old data, v1 data
