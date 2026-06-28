SUMMARY = "Static network setup for payload"
SECTION = "PETALINUX/apps"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI += "file://payload-net-setup.sh"
SRC_URI += "file://payload-netcfg.service"

S = "${WORKDIR}"

inherit systemd

SYSTEMD_SERVICE:${PN} = "payload-netcfg.service"
SYSTEMD_AUTO_ENABLE = "enable"

do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${WORKDIR}/payload-net-setup.sh ${D}${bindir}/payload-net-setup.sh

    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/payload-netcfg.service ${D}${systemd_system_unitdir}/payload-netcfg.service
}

FILES:${PN} += "${bindir}/payload-net-setup.sh"
FILES:${PN} += "${systemd_system_unitdir}/payload-netcfg.service"
