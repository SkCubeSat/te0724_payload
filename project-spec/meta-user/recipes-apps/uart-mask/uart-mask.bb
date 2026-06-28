#
# This file is the uart-mask recipe.
#

SUMMARY = "Mask serial getty on ttyPS0"
SECTION = "PETALINUX/apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

S = "${WORKDIR}"

do_install() {
    install -d ${D}${sysconfdir}/systemd/system
    ln -sf /dev/null ${D}${sysconfdir}/systemd/system/serial-getty@ttyPS0.service
}

FILES:${PN} += "${sysconfdir}/systemd/system/serial-getty@ttyPS0.service"
