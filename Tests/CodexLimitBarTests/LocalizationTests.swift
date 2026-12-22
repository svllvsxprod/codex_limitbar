import XCTest
@testable import CodexLimitBar

final class LocalizationTests: XCTestCase {
    func testSelectsEnglishAndRussianTranslations() {
        XCTAssertEqual(L10n.text("refresh", languageCode: "en"), "Refresh")
        XCTAssertEqual(L10n.text("refresh", languageCode: "ru"), "Обновить")
        XCTAssertEqual(
            L10n.text("failure_authentication", languageCode: "en"),
            "Your ChatGPT session expired. Use independent sign-in."
        )
        XCTAssertEqual(
            L10n.text("failure_authentication", languageCode: "ru"),
            "Сессия ChatGPT истекла. Выполните автономный вход."
        )
    }

    func testSystemPreferenceSelectsSupportedLanguage() {
        let localizations = ["en", "ru"]

        XCTAssertEqual(
            Bundle.preferredLocalizations(from: localizations, forPreferences: ["en-US"]).first,
            "en"
        )
        XCTAssertEqual(
            Bundle.preferredLocalizations(from: localizations, forPreferences: ["ru-RU"]).first,
            "ru"
        )
        XCTAssertEqual(
            Bundle.preferredLocalizations(from: localizations, forPreferences: ["de-DE"]).first,
            "en"
        )
    }

    func testEverySupportedLanguageContainsEveryString() {
        let keys = [
            "app_name",
            "credits_unlimited",
            "credits_heading",
            "credits_settings",
            "credits_settings_description",
            "credits_elevenLabs_description",
            "credits_vidiq_description",
            "credits_gptunnel_description",
            "credits_gptunnel_personal",
            "credits_gptunnel_organization",
            "credits_openAIBilling_description",
            "credits_qwenCloud_description",
            "credits_openai_login_title",
            "credits_openai_login_help",
            "credits_qwen_login_title",
            "credits_qwen_login_help",
            "credits_billing_sign_in_required",
            "credits_expiration_format",
            "credits_stale_format",
            "credits_money",
            "credits_key_for_format",
            "credits_key_advice",
            "autofill_settings",
            "autofill_help",
            "open_bitwarden",
            "reset_announced",
            "reset_banked",
            "reset_time_unknown",
            "reset_expected_format",
            "reset_eligibility",
            "reset_stale",
            "reset_none",
            "reset_unavailable",
            "reset_checking",
            "reset_notifications",
            "reset_notify_before",
            "reset_minutes_format",
            "reset_notifications_help",
            "reset_notifications_denied",
            "reset_open_settings",
            "reset_notifications_failed",
            "credits_connected",
            "credits_connect",
            "credits_disconnect",
            "credits_change_key",
            "credits_sign_in_again",
            "credits_api_key",
            "credits_save",
            "credits_get_key",
            "credits_auth_error",
            "credits_network_error",
            "credits_rate_limited",
            "credits_format_error",
            "credits_keychain_error",
            "credits_sign_in_required",
            "credits_renewal_format",
            "credits_pool_format",
            "credits_extra_short_format",
            "credits_period_balance",

            "credits_remaining_format",
            "credits_additional_format",
            "credits_checked_format",
            "credits_plan_inferred",
            "credits_period",
            "credits_cap_unavailable",
            "credits_no_limit",
            "credits_details",
            "edit_menu",
            "edit_undo",
            "edit_redo",
            "edit_cut",
            "edit_copy",
            "edit_paste",
            "edit_select_all",


            "menu_bar_accessibility_format",
            "today_spent_format",
            "usage_limits",
            "loading_limits",
            "stale_data",
            "updated",
            "independent_sign_in",
            "window_limit",
            "window_hours_format",
            "window_week",
            "window_minutes_format",
            "reset_format",
            "available_resets",
            "available_resets_description",
            "available_resets_unavailable",
            "sign_in_chatgpt",
            "creating_sign_in_code",
            "code_format",
            "code_copied_instruction",
            "cancel",
            "retry_sign_in",
            "refresh",
            "quit",
            "settings",
            "update_available_format",
            "app_version_format",
            "automatic_update_checks",
            "update_checks_description",
            "check_for_updates",
            "launch_at_login_prompt_title",
            "launch_at_login_prompt_description",
            "launch_at_login_enable",
            "launch_at_login_later",
            "ok",
            "back_to_limits",
            "launch_at_login",
            "launch_at_login_description",
            "launch_at_login_enabled",
            "launch_at_login_approval",
            "launch_at_login_install",
            "launch_at_login_unavailable",
            "open_login_items",
            "launch_at_login_error_format",
            "limit_code_review",
            "failure_source_unavailable",
            "failure_authentication",
            "failure_forbidden",
            "failure_rate_limited",
            "failure_vpn_unavailable",
            "failure_network",
            "failure_malformed_response"
        ]

        for language in ["en", "ru"] {
            for key in keys {
                XCTAssertNotEqual(L10n.text(key, languageCode: language), key)
            }
        }
    }
}
