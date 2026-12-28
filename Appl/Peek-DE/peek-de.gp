#
# SPDX-License-Identifier: Apache-2.0
#
# Glue parameters: application identity, imported libraries, resource sharing,
# heap estimate, and exported object classes.

name peek.app
longname "Peek"
type appl, process
class PeekProcessClass
appobj PeekApp
tokenchars "PEEK"
tokenid 8
heapspace 8K
library geos
library ui
library extui
resource AppResource ui-object
resource PeekIconResource lmem read-only shared
resource Interface ui-object
resource GraphContent object
resource PeekDialogStrings data read-only shared
resource PeekCode code read-only shared

export PeekMemoryGraphClass
export PeekHeaderTableClass
export PeekHeaderTreeClass
export PeekSortHeaderClass
