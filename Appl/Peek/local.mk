# SPDX-License-Identifier: Apache-2.0
# Find native UI sources in the UI subdirectory from source or Installed.
.PATH.ui : UI $(INSTALL_DIR)/UI
.PATH.uih : UI $(INSTALL_DIR)/UI
UICFLAGS += -IUI -I$(INSTALL_DIR)/UI
# mkmf small-model detection lists only sources at the application root.
# UI_TO_RDFS is generated separately; SRCS drives dependency regeneration.
SRCS += UI/peek.ui UI/peekIcons.ui UI/extui.uih
#include <$(SYSMAKEFILE)>

# A new Installed build directory might have no UI output directory yet.
# Preserve the native .ui -> .rdef transformation when it already exists.
#if !exists($(CURRENT_DIR)/UI)
UI/peek.rdef : $(INSTALL_DIR)/UI/peek.ui
	mkdir UI
	$(UIC) -p $(UICPP) $(UICFLAGS) -o $(.TARGET) $(INSTALL_DIR)/UI/peek.ui
#endif
