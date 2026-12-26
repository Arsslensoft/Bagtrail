/// The record keys. Each is one file, `<key>.json`, in the records folder.
abstract final class StorageKeys {
  static const luggages = 'luggages_data';
  static const trips = 'trips_data';
  static const appearance = 'app_appearance';
  static const customsCache = 'customs_analysis_cache';
  static const customsChecklist = 'customs_checklist';
  static const customsItemFacts = 'customs_item_facts';
  static const claimPack = 'claim_pack';
  static const foundTags = 'found_tags';
  static const packingLists = 'packing_lists';
  static const productNames = 'product_names';
  static const packingTemplates = 'packing_templates';
  static const returnChecks = 'return_checks';
  static const tagGuard = 'tag_guard';
  static const tagGuardSettings = 'tag_guard_settings';
  static const departureBoardSettings = 'departure_board_settings';

  /// What deleting the app's data keeps: how the app looks.
  static const keptOnDelete = {appearance};

  /// What stays in plain text with the app lock on: how the app looks, so
  /// the lock screen wears it.
  static const plainWhenLocked = {appearance};
}
