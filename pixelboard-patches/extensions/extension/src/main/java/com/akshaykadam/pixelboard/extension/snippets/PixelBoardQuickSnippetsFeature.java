package com.akshaykadam.pixelboard.extension.snippets;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import org.json.JSONArray;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

import com.akshaykadam.pixelboard.extension.settings.GboardPatchesSettings;
import com.akshaykadam.pixelboard.extension.settings.GboardPatchesSettingsContract;

/**
 * Local quick-snippet library. Snippets stay on-device and can be copied
 * from PixelBoard settings for insertion into any app.
 */
public final class PixelBoardQuickSnippetsFeature
        implements GboardPatchesSettingsContract.Feature {
    private static final String TAG = "PixelBoardSnippets";
    private static final String PREF_KEY_SNIPPETS = "quick_text_snippets_v1";
    private static final int MAX_SNIPPETS = 100;
    private static final int MAX_LENGTH = 2000;

    @Override
    public String getEntryTitle() {
        return "Quick Text Snippets";
    }

    @Override
    public String getEntrySummary() {
        return "Save reusable phrases on this device and copy them when needed.";
    }

    @Override
    public boolean isAvailable(Context context) {
        return context != null;
    }

    @Override
    public GboardPatchesSettingsContract.Screen buildScreen(
            GboardPatchesSettingsContract.FeatureHost host) {
        if (host == null || host.getContext() == null) {
            return new GboardPatchesSettingsContract.Screen(
                    getEntryTitle(), "PixelBoard", getEntryTitle(),
                    "Snippets are stored locally on this device.",
                    Collections.emptyList(), Collections.emptyList());
        }

        Context context = host.getContext();
        List<String> snippets = readSnippets(context);
        List<GboardPatchesSettingsContract.Row> rows =
                new ArrayList<GboardPatchesSettingsContract.Row>();

        rows.add(new GboardPatchesSettingsContract.PrimaryCommandRow(
                "Add a snippet",
                "Save a reusable phrase, address, response, or template.",
                true,
                () -> GboardPatchesSettingsContract.showTextInputDialog(
                        host,
                        "New text snippet",
                        "Enter text to save",
                        "",
                        value -> {
                            String cleaned = value == null ? "" : value.trim();
                            if (cleaned.isEmpty()) {
                                GboardPatchesSettingsContract.showMessage(
                                        host, "A snippet cannot be empty.");
                                return;
                            }
                            if (cleaned.length() > MAX_LENGTH) {
                                GboardPatchesSettingsContract.showMessage(
                                        host, "Snippets can contain up to 2,000 characters.");
                                return;
                            }
                            List<String> updated = readSnippets(context);
                            if (updated.size() >= MAX_SNIPPETS) {
                                GboardPatchesSettingsContract.showMessage(
                                        host, "Snippet limit reached (100).");
                                return;
                            }
                            updated.add(cleaned);
                            writeSnippets(context, updated);
                            GboardPatchesSettingsContract.refresh(host);
                        })));

        for (int i = 0; i < snippets.size(); i++) {
            final String snippet = snippets.get(i);
            final int index = i;
            String preview = snippet.replace('\n', ' ');
            if (preview.length() > 90) {
                preview = preview.substring(0, 87) + "...";
            }
            rows.add(new GboardPatchesSettingsContract.CommandRow(
                    "Snippet " + (i + 1),
                    preview,
                    true,
                    () -> showSnippetActions(host, context, snippet)));
        }

        List<GboardPatchesSettingsContract.Section> sections =
                new ArrayList<GboardPatchesSettingsContract.Section>();
        sections.add(new GboardPatchesSettingsContract.Section(
                "Your snippets (" + snippets.size() + "/100)", rows));

        if (!snippets.isEmpty()) {
            List<GboardPatchesSettingsContract.Row> managementRows =
                    new ArrayList<GboardPatchesSettingsContract.Row>();
            managementRows.add(new GboardPatchesSettingsContract.CommandRow(
                    "Delete all snippets",
                    "Permanently clear this device's saved snippets.",
                    true,
                    () -> GboardPatchesSettingsContract.showChoiceDialog(
                            host,
                            "Delete all snippets?",
                            new String[]{"Cancel", "Delete all"},
                            new String[]{"cancel", "delete"},
                            "cancel",
                            null,
                            () -> { },
                            choice -> {
                                if ("delete".equals(choice)) {
                                    writeSnippets(context, Collections.emptyList());
                                    GboardPatchesSettingsContract.refresh(host);
                                }
                            })));
            sections.add(new GboardPatchesSettingsContract.Section(
                    "Manage snippets", managementRows));
        }

        return new GboardPatchesSettingsContract.Screen(
                getEntryTitle(),
                "PixelBoard",
                getEntryTitle(),
                "Stored locally. Tap any snippet to copy it, then paste it into your current app.",
                Collections.emptyList(),
                sections,
                GboardPatchesSettingsContract.RefreshPolicy.none(),
                GboardPatchesSettingsContract.PanelStyle.FLAT);
    }

    private static void showSnippetActions(
            GboardPatchesSettingsContract.FeatureHost host,
            Context context,
            String snippet) {
        GboardPatchesSettingsContract.showChoiceDialog(
                host,
                "Snippet actions",
                new String[]{"Copy", "Edit", "Delete", "Cancel"},
                new String[]{"copy", "edit", "delete", "cancel"},
                "cancel",
                null,
                () -> { },
                action -> {
                    if ("copy".equals(action)) {
                        copySnippet(host, context, snippet);
                    } else if ("edit".equals(action)) {
                        editSnippet(host, context, snippet);
                    } else if ("delete".equals(action)) {
                        deleteSnippet(host, context, snippet);
                    }
                });
    }

    private static void editSnippet(
            GboardPatchesSettingsContract.FeatureHost host,
            Context context,
            String original) {
        GboardPatchesSettingsContract.showTextInputDialog(
                host, "Edit text snippet", "Update the saved text", original,
                value -> {
                    String cleaned = value == null ? "" : value.trim();
                    if (cleaned.isEmpty() || cleaned.length() > MAX_LENGTH) {
                        GboardPatchesSettingsContract.showMessage(host,
                                "Snippet must contain 1 to 2,000 characters.");
                        return;
                    }
                    List<String> snippets = readSnippets(context);
                    int index = snippets.indexOf(original);
                    if (index < 0) {
                        GboardPatchesSettingsContract.showMessage(host,
                                "This snippet no longer exists.");
                        return;
                    }
                    snippets.set(index, cleaned);
                    writeSnippets(context, snippets);
                    GboardPatchesSettingsContract.refresh(host);
                });
    }

    private static void deleteSnippet(
            GboardPatchesSettingsContract.FeatureHost host,
            Context context,
            String snippet) {
        GboardPatchesSettingsContract.showChoiceDialog(
                host, "Delete this snippet?",
                new String[]{"Cancel", "Delete"},
                new String[]{"cancel", "delete"}, "cancel", null, () -> { },
                action -> {
                    if ("delete".equals(action)) {
                        List<String> snippets = readSnippets(context);
                        if (snippets.remove(snippet)) {
                            writeSnippets(context, snippets);
                            GboardPatchesSettingsContract.refresh(host);
                        }
                    }
                });
    }

    private static void copySnippet(
            GboardPatchesSettingsContract.FeatureHost host,
            Context context,
            String snippet) {
        try {
            ClipboardManager clipboard = (ClipboardManager)
                    context.getSystemService(Context.CLIPBOARD_SERVICE);
            if (clipboard == null) {
                GboardPatchesSettingsContract.showMessage(host,
                        "Clipboard is unavailable on this device.");
                return;
            }
            clipboard.setPrimaryClip(ClipData.newPlainText("PixelBoard snippet", snippet));
            GboardPatchesSettingsContract.showMessage(host, "Snippet copied.");
        } catch (Throwable throwable) {
            Log.w(TAG, "Unable to copy snippet", throwable);
            GboardPatchesSettingsContract.showMessage(host, "Could not copy this snippet.");
        }
    }

    private static List<String> readSnippets(Context context) {
        try {
            SharedPreferences prefs = GboardPatchesSettings.preferences(context);
            JSONArray array = new JSONArray(prefs.getString(PREF_KEY_SNIPPETS, "[]"));
            List<String> snippets = new ArrayList<String>();
            for (int i = 0; i < array.length() && snippets.size() < MAX_SNIPPETS; i++) {
                String value = array.optString(i, "");
                if (!value.trim().isEmpty() && value.length() <= MAX_LENGTH) {
                    snippets.add(value);
                }
            }
            return snippets;
        } catch (Throwable throwable) {
            Log.w(TAG, "Unable to read snippets", throwable);
            return new ArrayList<String>();
        }
    }

    private static void writeSnippets(Context context, List<String> snippets) {
        JSONArray array = new JSONArray();
        if (snippets != null) {
            for (String snippet : snippets) {
                if (snippet != null && !snippet.trim().isEmpty()
                        && snippet.length() <= MAX_LENGTH
                        && array.length() < MAX_SNIPPETS) {
                    array.put(snippet);
                }
            }
        }
        GboardPatchesSettings.preferences(context).edit()
                .putString(PREF_KEY_SNIPPETS, array.toString())
                .apply();
    }
}
