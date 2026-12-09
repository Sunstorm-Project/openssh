PKG_CODE="SSTossh"
VERSION="10.6p2"
URL="https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-10.6p2.tar.gz"
SHA256="9ae44872090cf2f06b3cf9ff147e7f16f309671340763ed2f99248398ae29d5b"

build_openssh() {
    banner "Building: openssh ${VERSION}"
    ensure_deps openssh || return 1
    local dest="${STAGING}/openssh"
    rm -rf "$dest" "${WORK}/openssh-${VERSION}"

    download "${URL}" "${SOURCES}/openssh-${VERSION}.tar.gz" || return 1
    verify_sha256 "${SOURCES}/openssh-${VERSION}.tar.gz" "${SHA256}" || return 1
    cd "$WORK" && tar xf "${SOURCES}/openssh-${VERSION}.tar.gz"

    # OpenSSH needs manual build because its make install uses host strip
    local builddir="${WORK}/openssh-build"
    rm -rf "$builddir"
    mkdir -p "$builddir"
    cd "$builddir"

    # Load shared SST cross-compile cache as env vars.  Among other
    # things this provides the ossh_cv_utmp{,x}_h_has_* presets that
    # tell openssh's OSSH_CHECK_HEADER_FOR_FIELD macro the correct
    # Solaris 7 struct utmp/utmpx field layout (see the refactor in
    # commit ab0a460 that retired the post-configure config.h sed).
    source_sst_cache

    log "  Configuring openssh..."
    # The pre-auth child cannot reopen the host entropy socket after chroot.
    # Select OpenSSH's fork-aware portable generator, seeded through OpenSSL.
    ac_cv_func_arc4random=no ac_cv_func_arc4random_buf=no \
    ac_cv_func_arc4random_stir=no ac_cv_func_arc4random_uniform=no \
    "${WORK}/openssh-${VERSION}/configure" \
        --host="${TARGET}" \
        --build="${BUILD}" \
        --prefix="${PREFIX}" \
        --with-sysroot="${SYSROOT}" \
        --sysconfdir="${PREFIX}/etc/ssh" \
        --with-privsep-user=sshd \
        --with-privsep-path=/var/empty/sshd \
        --without-pam \
        --without-rpath \
        --with-default-path="/usr/bin:${PREFIX}/bin" \
        --with-superuser-path="/usr/bin:/usr/sbin:${PREFIX}/bin:${PREFIX}/sbin" \
        --with-lastlog=/var/adm/lastlog \
        --with-mantype=man \
        --without-zlib-version-check \
        --with-sandbox=no \
        CC="${CC}" \
        CXX="${CXX}" \
        AR="${AR}" \
        AS="${AS}" \
        LD="${LD}" \
        RANLIB="${RANLIB}" \
        STRIP="${STRIP}" \
        NM="${NM}" \
        CPPFLAGS="${COMMON_CPPFLAGS} -D_PATH_MAILDIR=\\\"/var/mail/\\\"" \
        CFLAGS="${COMMON_CFLAGS}" \
        LDFLAGS="${COMMON_LDFLAGS}" \
        LIBS="${COMMON_LIBS} -lssl -lcrypto -lz" \
        > "${LOGS}/openssh-configure.log" 2>&1 \
    || { log "  Configure FAILED. Last 50 lines:"; tail -50 "${LOGS}/openssh-configure.log"; return 1; }

    # Note: Solaris 7's struct utmp/utmpx field layout (no ut_host in utmp,
    # no ut_tv anywhere, no ut_addr / ut_addr_v6) is preset in
    # cross-build-userland/sst-config.cache via ossh_cv_*_has_* variables,
    # which OpenSSH's OSSH_CHECK_HEADER_FOR_FIELD macro honours before
    # running its own grep-based probe.  No post-configure config.h sed.

    log "  Building openssh..."
    logged_make "${LOGS}/openssh-make.log" -j"${NPROC}"

    log "  Installing openssh to staging..."
    # Use STRIP_OPT="" to prevent host strip from being called on SPARC binaries
    # (our pkg_staging function uses the cross-strip later)
    logged_make "${LOGS}/openssh-install.log" install-nokeys DESTDIR="${dest}" STRIP_OPT=""

    # Own the identity paths without ever packaging a build machine's keys.
    # Solaris e/preserve keeps existing target identities during upgrades;
    # the init script generates missing identities from empty placeholders.
    for ktype in rsa ecdsa ed25519; do
        : > "${dest}${PREFIX}/etc/ssh/ssh_host_${ktype}_key"
        : > "${dest}${PREFIX}/etc/ssh/ssh_host_${ktype}_key.pub"
        chmod 0600 "${dest}${PREFIX}/etc/ssh/ssh_host_${ktype}_key"
        chmod 0644 "${dest}${PREFIX}/etc/ssh/ssh_host_${ktype}_key.pub"
    done

    mkdir -p "${dest}/etc/default"
    printf 'ENABLE_SSHD=yes\n' > "${dest}/etc/default/sst_sshd"

    # Install privsep directory and init script
    mkdir -p "${dest}/var/empty/sshd"
    chmod 755 "${dest}/var/empty/sshd"
    mkdir -p "${dest}/etc/init.d" "${dest}/etc/rc0.d" "${dest}/etc/rc1.d" \
             "${dest}/etc/rc2.d" "${dest}/etc/rcS.d"

    # Create sshd init script
    cat > "${dest}/etc/init.d/sst_sshd" <<'INITEOF'
#!/bin/sh
SSHD=/opt/sst/sbin/sshd
KEYGEN=/opt/sst/bin/ssh-keygen
SSH_DIR=/opt/sst/etc/ssh
ECHO=/usr/bin/echo
pidfile=/var/run/sshd.pid

check_pid_dir() {
    if [ ! -d /var/run ]; then
        mkdir -p /var/run
        chown root:sys /var/run
        chmod 755 /var/run
    fi
}
do_hostkeygen() {
    for ktype in rsa ecdsa ed25519; do
        kfile="${SSH_DIR}/ssh_host_${ktype}_key"
        if [ ! -s "$kfile" ]; then
            # ssh-keygen prompts before replacing even an empty package
            # placeholder; remove that placeholder before generating locally.
            if [ -f "$kfile" ]; then
                /usr/bin/rm -f "$kfile" || return 1
            fi
            if [ -f "$kfile.pub" ] && [ ! -s "$kfile.pub" ]; then
                /usr/bin/rm -f "$kfile.pub" || return 1
            fi
            $ECHO "Generating ${kfile}:\c"
            $KEYGEN -q -t $ktype -f "$kfile" -N '' > /dev/null 2>&1 || return 1
            $ECHO "."
        fi
        /usr/bin/chmod 0600 "$kfile" || return 1
    done
}
kill_sshd() {
    if [ -r $pidfile ]; then
        sshd_pid=`cat $pidfile`
        ps -p $sshd_pid | grep sshd > /dev/null
        if [ $? -eq 0 ]; then
            /usr/bin/kill -15 $sshd_pid
        fi
    fi
}
mode=$1
set `/usr/xpg4/bin/id -u`
if [ $1 = "0" ]; then
    case $mode in
        start)
            if grep '^ENABLE_SSHD=no$' /etc/default/sst_sshd >/dev/null 2>&1; then
                exit 0
            fi
            kill_sshd
            if test -x $SSHD; then
                check_pid_dir || exit 1
                /etc/init.d/sst_prngd start || exit 1
                do_hostkeygen || exit 1
                $ECHO "Starting sshd:\c"
                LD_LIBRARY_PATH=/opt/sst/lib; export LD_LIBRARY_PATH
                $SSHD || exit 1
                $ECHO "."
            fi
            ;;
        stop)
            kill_sshd
            exit 0
            ;;
        restart)
            $0 start
            ;;
        *)
            echo "Usage: $0 {start|stop|restart}"
            ;;
    esac
else
    echo "$0: this script must be run as root... fatal error"
fi
INITEOF
    chmod 755 "${dest}/etc/init.d/sst_sshd"

    # RC symlinks
    ln -sf ../init.d/sst_sshd "${dest}/etc/rc0.d/K02sst_sshd"
    ln -sf ../init.d/sst_sshd "${dest}/etc/rc1.d/K02sst_sshd"
    ln -sf ../init.d/sst_sshd "${dest}/etc/rcS.d/K02sst_sshd"
    ln -sf ../init.d/sst_sshd "${dest}/etc/rc2.d/S98sst_sshd"

    pkg_staging "${PKG_CODE}" "${VERSION}" "${dest}" "${PACKAGES_DIR}/openssh"
}
