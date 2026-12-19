class VersionCompareUtils {
  static int compareVersion(String ver1, String ver2) {
    List<String> v1 = ver1.split(".");
    List<String> v2 = ver2.split(".");
    if (v1.length == v2.length) {
      for (int i = 0; i < v1.length; ++i) {
        int n1 = int.tryParse(v1[i]) ?? 0;
        int n2 = int.tryParse(v2[i]) ?? 0;
        if (n1 < n2) {
          return -1;
        }
        if (n1 > n2) {
          return 1;
        }
      }
    }

    return 0;
  }

  static int compareVersionWithLength(String ver1, String ver2, int length) {
    List<String> v1 = ver1.split(".");
    List<String> v2 = ver2.split(".");
    for (int i = 0; i < length; ++i) {
      int n1 = i < v1.length ? int.tryParse(v1[i]) ?? 0 : 0;
      int n2 = i < v2.length ? int.tryParse(v2[i]) ?? 0 : 0;
      if (n1 < n2) {
        return -1;
      }
      if (n1 > n2) {
        return 1;
      }
    }
    return 0;
  }
}
