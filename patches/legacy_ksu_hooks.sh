#!/usr/bin/env bash
# Patches author: weishu <twsxtd@gmail.com>
# Shell author: xiaoleGun <1592501605@qq.com>
#               bdqllW <bdqllT@gmail.com>
# Tested kernel versions: 5.4, 4.19, 4.14, 4.9

set -euo pipefail

_sed_i() {
    if sed --version >/dev/null 2>&1; then
        sed -i "$@"
    else
        sed -i '' "$@"
    fi
}

patch_files=(
    fs/exec.c
    fs/open.c
    fs/read_write.c
    fs/stat.c
    drivers/input/input.c
)

for i in "${patch_files[@]}"; do
    [ -f "$i" ] || { echo "Warning: $i not found, skipping"; continue; }

    if grep -qE "ksu_handle_|CONFIG_KSU" "$i"; then
        echo "Warning: $i already contains KernelSU hooks"
        continue
    fi

    case $i in

    # fs/ changes
    ## exec.c
    fs/exec.c)
        _sed_i '/static int do_execveat_common/i\
#ifdef CONFIG_KSU\
extern bool ksu_execveat_hook __read_mostly;\
extern int ksu_handle_execveat(int *fd, struct filename **filename_ptr, void *argv,\
			void *envp, int *flags);\
extern int ksu_handle_execveat_sucompat(int *fd, struct filename **filename_ptr,\
				 void *argv, void *envp, int *flags);\
#endif' fs/exec.c
        if grep -q "return __do_execve_file(fd, filename, argv, envp, flags, NULL);" fs/exec.c; then
            _sed_i '/return __do_execve_file(fd, filename, argv, envp, flags, NULL);/i\
	#ifdef CONFIG_KSU\
	if (unlikely(ksu_execveat_hook))\
		ksu_handle_execveat(&fd, &filename, &argv, &envp, &flags);\
	else\
		ksu_handle_execveat_sucompat(&fd, &filename, &argv, &envp, &flags);\
	#endif' fs/exec.c
        else
            _sed_i '/if (IS_ERR(filename))/i\
	#ifdef CONFIG_KSU\
	if (unlikely(ksu_execveat_hook))\
		ksu_handle_execveat(&fd, &filename, &argv, &envp, &flags);\
	else\
		ksu_handle_execveat_sucompat(&fd, &filename, &argv, &envp, &flags);\
	#endif' fs/exec.c
        fi
        ;;

    ## open.c
    fs/open.c)
        if grep -q "long do_faccessat(int dfd, const char __user \*filename, int mode)" fs/open.c; then
            _sed_i '/long do_faccessat(int dfd, const char __user \*filename, int mode)/i\
#ifdef CONFIG_KSU\
extern int ksu_handle_faccessat(int *dfd, const char __user **filename_user, int *mode,\
			 int *flags);\
#endif' fs/open.c
        else
            _sed_i '/SYSCALL_DEFINE3(faccessat, int, dfd, const char __user \*, filename, int, mode)/i\
#ifdef CONFIG_KSU\
extern int ksu_handle_faccessat(int *dfd, const char __user **filename_user, int *mode,\
			 int *flags);\
#endif' fs/open.c
        fi
        _sed_i '/if (mode & ~S_IRWXO)/i\
	#ifdef CONFIG_KSU\
	ksu_handle_faccessat(&dfd, &filename, &mode, NULL);\
	#endif' fs/open.c
        ;;

    ## read_write.c
    fs/read_write.c)
        ;;

    ## stat.c
    fs/stat.c)
        _sed_i '/SYSCALL_DEFINE2(fstat64,/,/^}/{/error = cp_new_stat64(&stat, statbuf);/a\
#ifdef CONFIG_KSU\
        { extern void ksu_handle_fstat64_ret(unsigned int *fd, struct stat64 __user **statbuf_ptr); unsigned int __ksu_fd = fd; ksu_handle_fstat64_ret(&__ksu_fd, &statbuf); }\
#endif
}' fs/stat.c
        _sed_i '/We only trust the superuser with rebooting the system/i\
#ifdef CONFIG_KSU\
        { extern int ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd, void __user **arg); ksu_handle_sys_reboot(magic1, magic2, cmd, \&arg); }\
#endif' kernel/reboot.c
        _sed_i '/error = cp_new_stat(&stat, statbuf);/a\
#ifdef CONFIG_KSU\
        { extern void ksu_handle_newfstat_ret(unsigned int *fd, struct stat __user **statbuf_ptr); ksu_handle_newfstat_ret(&fd, &statbuf); }\
#endif' fs/stat.c
        if grep -q "int vfs_statx(int dfd, const char __user \*filename, int flags," fs/stat.c; then
            _sed_i '/int vfs_statx(int dfd, const char __user \*filename, int flags,/i\
#ifdef CONFIG_KSU\
extern int ksu_handle_stat(int *dfd, const char __user **filename_user, int *flags);\
#endif' fs/stat.c
            _sed_i '/unsigned int lookup_flags = LOOKUP_FOLLOW | LOOKUP_AUTOMOUNT;/a\
\
	#ifdef CONFIG_KSU\
	ksu_handle_stat(&dfd, &filename, &flags);\
	#endif' fs/stat.c
        else
            _sed_i '/int vfs_fstatat(int dfd, const char __user \*filename, struct kstat \*stat,/i\
#ifdef CONFIG_KSU\
extern int ksu_handle_stat(int *dfd, const char __user **filename_user, int *flags);\
#endif' fs/stat.c
            _sed_i '/if ((flag & ~(AT_SYMLINK_NOFOLLOW | AT_NO_AUTOMOUNT |/i\
	#ifdef CONFIG_KSU\
	ksu_handle_stat(&dfd, &filename, &flag);\
	#endif' fs/stat.c
        fi
        ;;

    # drivers/input changes
    ## input.c
    drivers/input/input.c)
        _sed_i '/static void input_handle_event/i\
#ifdef CONFIG_KSU\
extern bool ksu_input_hook __read_mostly;\
extern int ksu_handle_input_handle_event(unsigned int *type, unsigned int *code, int *value);\
#endif' drivers/input/input.c
        _sed_i '/int disposition = input_get_disposition(dev, type, code, &value);/a\
	#ifdef CONFIG_KSU\
	if (unlikely(ksu_input_hook))\
		ksu_handle_input_handle_event(&type, &code, &value);\
	#endif' drivers/input/input.c
        ;;
    esac

done
