/* Exercise the unmodified C API from the Garret DyBase 0.21 distribution. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "dybase.h"

static void on_error(int code, const char *message)
{
    fprintf(stderr, "DyBase error %d: %s\n", code, message);
    exit(1);
}

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "Failed at line %d: %s\n", __LINE__, #condition); return 1; } } while (0)

int main(int argc, char **argv)
{
    int key = 73, value = 314159, type, length;
    dybase_oid_t root, record, *selection = NULL;
    dybase_handle_t h;
    dybase_storage_t db;
    void *data;
    char *name;
    CHECK(argc == 3);
    db = dybase_open(argv[2], 0, on_error);
    CHECK(db);
    if (strcmp(argv[1], "write") == 0) {
        CHECK(dybase_get_root_object(db) == 0);
        record = dybase_allocate_object(db);
        CHECK(record);
        h = dybase_begin_store_object(db, record, "Sample");
        CHECK(h);
        dybase_store_object_field(h, "value", dybase_int_type, &value, 0);
        dybase_end_store_object(h);
        root = dybase_create_index(db, dybase_int_type, 1);
        CHECK(root);
        CHECK(dybase_insert_in_index(db, root, &key, dybase_int_type, 0, record, 0));
        dybase_set_root_object(db, root);
        dybase_commit(db);
    } else {
        CHECK(strcmp(argv[1], "read") == 0);
        root = dybase_get_root_object(db);
        CHECK(root);
        CHECK(dybase_index_search(db, root, dybase_int_type, &key, 0, 1,
                                  &key, 0, 1, &selection) == 1);
        record = selection[0];
        dybase_free_selection(db, selection, 1);
        h = dybase_begin_load_object(db, record);
        CHECK(h && strcmp(dybase_get_class_name(h), "Sample") == 0);
        name = dybase_next_field(h);
        CHECK(name && strcmp(name, "value") == 0);
        dybase_get_value(h, &type, &data, &length);
        CHECK(type == dybase_int_type && *(int *)data == value);
        CHECK(dybase_next_field(h) == NULL);
    }
    dybase_close(db);
    printf("DyBase 0.21 %u-bit %s passed\n", (unsigned)(8 * sizeof(void *)), argv[1]);
    return 0;
}
