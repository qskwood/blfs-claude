# Changed from the book, which uses 002 for ordinary users: that makes new files
# group-writable, and OpenSSH refuses keys and settings with those permissions
umask 022
