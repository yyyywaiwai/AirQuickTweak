#include <errno.h>
#include <fcntl.h>
#include <sqlite3.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// iOS 15 attributes CoreBluetooth requests to the AirDrop extension that hosts
// the tweak. Its missing Bluetooth TCC row is reported as denied, even though
// the system's own AirDrop discovery still works. Limit this helper to the one
// extension/service pair; postinst further limits invocation to Darwin 21.
static const char *const service = "kTCCServiceBluetoothAlways";
static const char *const client = "com.apple.Sharing.AirDrop";

#ifdef AQ_PERMISSION_TEST
static const char *db_path(void) { return getenv("AQ_TEST_DB"); }
static const char *marker_dir(void) { return getenv("AQ_TEST_MARKER_DIR"); }
static const char *marker_path(void) { return getenv("AQ_TEST_MARKER"); }
#else
static const char *db_path(void) { return "/var/mobile/Library/TCC/TCC.db"; }
static const char *marker_dir(void) { return "/var/jb/Library/AirQuick"; }
static const char *marker_path(void) { return "/var/jb/Library/AirQuick/ble-permission-owned"; }
#endif

static int db_error(sqlite3 *db, const char *operation) {
    fprintf(stderr, "AirQuickBLEPermission %s: %s\n", operation, sqlite3_errmsg(db));
    return 1;
}

static int query_row(sqlite3 *db, int *present, int *ours) {
    static const char sql[] =
        "SELECT auth_value,auth_reason,auth_version,csreq,policy_id,"
        "indirect_object_identifier_type,indirect_object_identifier,flags "
        "FROM access WHERE service=? AND client=? AND client_type=0";
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) return db_error(db, "prepare query");
    sqlite3_bind_text(stmt, 1, service, -1, SQLITE_STATIC);
    sqlite3_bind_text(stmt, 2, client, -1, SQLITE_STATIC);
    int result = sqlite3_step(stmt);
    *present = result == SQLITE_ROW;
    const unsigned char *indirect = *present ? sqlite3_column_text(stmt, 6) : NULL;
    *ours = *present && indirect && sqlite3_column_int(stmt, 0) == 2 &&
        sqlite3_column_int(stmt, 1) == 4 && sqlite3_column_int(stmt, 2) == 1 &&
        sqlite3_column_type(stmt, 3) == SQLITE_NULL &&
        sqlite3_column_type(stmt, 4) == SQLITE_NULL &&
        sqlite3_column_int(stmt, 5) == 0 &&
        strcmp((const char *)indirect, "UNUSED") == 0 &&
        sqlite3_column_int(stmt, 7) == 0;
    sqlite3_finalize(stmt);
    if (result != SQLITE_ROW && result != SQLITE_DONE) return db_error(db, "query");
    return 0;
}

static int marker_state(void) {
    FILE *file = fopen(marker_path(), "r");
    if (!file) return errno == ENOENT ? 0 : -1;
    char state[16] = {0};
    size_t count = fread(state, 1, sizeof(state) - 1, file);
    int failed = ferror(file);
    fclose(file);
    if (failed) return -1;
    if (count == 8 && strcmp(state, "pending\n") == 0) return 1;
    if (count == 6 && strcmp(state, "owned\n") == 0) return 2;
    return -1;
}

static int write_marker(const char *state, int exclusive) {
    int flags = O_WRONLY | O_CLOEXEC | (exclusive ? O_CREAT | O_EXCL : O_TRUNC);
    int fd = open(marker_path(), flags, 0600);
    if (fd < 0) return 1;
    size_t length = strlen(state);
    int failed = write(fd, state, length) != (ssize_t)length || fsync(fd) != 0;
    if (close(fd) != 0) failed = 1;
    return failed;
}

static int grant(sqlite3 *db) {
    int present = 0, ours = 0;
    int state = marker_state();
    if (state < 0) { fprintf(stderr, "AirQuickBLEPermission invalid marker\n"); return 1; }
    if (sqlite3_exec(db, "BEGIN IMMEDIATE", NULL, NULL, NULL) != SQLITE_OK) return db_error(db, "begin");
    if (query_row(db, &present, &ours)) goto rollback;
    if (present) {
        if (state == 1 && ours && write_marker("owned\n", 0)) goto rollback;
        if (sqlite3_exec(db, "COMMIT", NULL, NULL, NULL) != SQLITE_OK) return db_error(db, "commit");
        puts("existing");
        return 0;
    }
    if (state == 2) {
        sqlite3_exec(db, "ROLLBACK", NULL, NULL, NULL);
        puts("removed-externally");
        return 0;
    }
    if (state == 1) {
        if (unlink(marker_path()) != 0) goto rollback;
    }
    if (mkdir(marker_dir(), 0700) != 0 && errno != EEXIST) goto rollback;
    if (write_marker("pending\n", 1)) {
        unlink(marker_path());
        goto rollback;
    }
    static const char insert[] =
        "INSERT INTO access(service,client,client_type,auth_value,auth_reason,auth_version,"
        "csreq,policy_id,indirect_object_identifier_type,indirect_object_identifier,flags)"
        " VALUES(?,?,0,2,4,1,NULL,NULL,0,'UNUSED',0)";
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, insert, -1, &stmt, NULL) != SQLITE_OK) goto rollback_marker;
    sqlite3_bind_text(stmt, 1, service, -1, SQLITE_STATIC);
    sqlite3_bind_text(stmt, 2, client, -1, SQLITE_STATIC);
    int result = sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    if (result != SQLITE_DONE) goto rollback_marker;
    if (sqlite3_exec(db, "COMMIT", NULL, NULL, NULL) != SQLITE_OK) goto rollback_marker;
    if (write_marker("owned\n", 0)) {
        fprintf(stderr, "AirQuickBLEPermission failed to finalize marker\n");
        return 1;
    }
    puts("granted");
    return 0;
rollback_marker:
    unlink(marker_path());
rollback:
    db_error(db, "grant");
    sqlite3_exec(db, "ROLLBACK", NULL, NULL, NULL);
    return 1;
}

static int revoke_grant(sqlite3 *db) {
    int state = marker_state();
    if (state == 0) { puts("unowned"); return 0; }
    if (state < 0) { fprintf(stderr, "AirQuickBLEPermission invalid marker\n"); return 1; }
    if (sqlite3_exec(db, "BEGIN IMMEDIATE", NULL, NULL, NULL) != SQLITE_OK) return db_error(db, "begin");
    int present = 0, ours = 0;
    if (query_row(db, &present, &ours)) goto rollback;
    if (ours) {
        static const char remove[] = "DELETE FROM access WHERE service=? AND client=? AND client_type=0";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(db, remove, -1, &stmt, NULL) != SQLITE_OK) goto rollback;
        sqlite3_bind_text(stmt, 1, service, -1, SQLITE_STATIC);
        sqlite3_bind_text(stmt, 2, client, -1, SQLITE_STATIC);
        int result = sqlite3_step(stmt);
        sqlite3_finalize(stmt);
        if (result != SQLITE_DONE) goto rollback;
    }
    if (sqlite3_exec(db, "COMMIT", NULL, NULL, NULL) != SQLITE_OK) return db_error(db, "commit");
    if (unlink(marker_path()) != 0) { perror("AirQuickBLEPermission unlink marker"); return 1; }
    puts(ours ? "revoked" : "preserved");
    return 0;
rollback:
    db_error(db, "revoke");
    sqlite3_exec(db, "ROLLBACK", NULL, NULL, NULL);
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 2 || (strcmp(argv[1], "grant") && strcmp(argv[1], "revoke") && strcmp(argv[1], "status"))) {
        fprintf(stderr, "usage: AirQuickBLEPermission grant|revoke|status\n");
        return 2;
    }
    if (!db_path() || !marker_dir() || !marker_path()) return 2;
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(db_path(), &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, NULL) != SQLITE_OK) {
        int result = db_error(db, "open");
        sqlite3_close(db);
        return result;
    }
    sqlite3_busy_timeout(db, 5000);
    int result;
    if (!strcmp(argv[1], "grant")) result = grant(db);
    else if (!strcmp(argv[1], "revoke")) result = revoke_grant(db);
    else {
        int present = 0, ours = 0;
        result = query_row(db, &present, &ours);
        if (!result) printf("%s marker=%d\n", present ? (ours ? "matching" : "other") : "absent", marker_state());
    }
    sqlite3_close(db);
    return result;
}
