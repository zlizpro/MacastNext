/* CLibMPV exists only to expose libmpv's C headers (client.h / render.h / render_gl.h)
 * to Swift via the module map in include/. This file just gives the target a source
 * unit so the build system has something to compile. */
void clibmpv_link_stub(void) {}
