package setup

import (
	"fmt"

	"dawngate/server/internal/setup/leafmips"
)

// stepLeafMips installs a player copy's two added files with the smaller distance versions of 16 leaf, grass and flower
// textures (leafmips): game\Data\zz_LeafMips3.snap and zz_LeafMips5.snap, made from the copy's own anshavar3.snap and
// anshavar5.snap. The full pictures stay as shipped. Without the two files the game draws as before, so deleting them is
// the way back. A build whose manifest lacks a source skips the step.
func (s *Setup) stepLeafMips(step, copy string) bool {
	if s.untouched(leafmips.PlantsSource) == "" || s.untouched(leafmips.TreesSource) == "" {
		return s.report(Skipped, step, fmt.Sprintf("this build has no %s or %s", leafmips.PlantsSource,
			leafmips.TreesSource))
	}
	ok := s.derivedFile(step+" (plants)", copy, leafmips.PlantsRel, leafmips.PlantsSource,
		leafmips.Game854PlantsSHA256, leafmips.BuildPlants, "grass and flowers for the distance")
	return s.derivedFile(step+" (trees)", copy, leafmips.TreesRel, leafmips.TreesSource,
		leafmips.Game854TreesSHA256, leafmips.BuildTrees, "tree leaves for the distance") && ok
}

// LeafMips runs only that step on one copy (server/tools/leafmips calls it for the developers' copies and for tests):
// nil when both files are current or were written, ErrIncomplete otherwise (Bad says why).
func (s *Setup) LeafMips(step, copy string) error {
	s.stepLeafMips(step, copy)
	return s.result()
}
