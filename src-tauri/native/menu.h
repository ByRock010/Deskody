#pragma once
#include <stdbool.h>
typedef void (*DeskodyMenuAction)(const char *action, const char *rule_id, bool enabled);
// Main thread: attach/detach the panel that opens below a real NSStatusItem.
bool deskody_menu_create(void *status_item, DeskodyMenuAction callback);
void deskody_menu_hide(void);
void deskody_menu_destroy(void);
// Any thread: publish committed service state/results. No AppKit mutation here.
void deskody_menu_snapshot(const char *json);
void deskody_menu_result(const char *error);
// Any thread: answers to the panel's own questions, matched by request number, as in notch.h.
void deskody_menu_search(const char *json);
void deskody_menu_drawer(const char *json);
void deskody_menu_suggestions(const char *json);
void deskody_menu_kept(const char *message);
