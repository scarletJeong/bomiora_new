part of 'weight_list_screen.dart';

extension _WeightListBody on _WeightListScreenState {
  // 6. 눈바디 이미지 (상세: 보기 전용 — 입력/삭제는 체중 입력 화면에서)
  Widget _buildBodyImages() {
    final frontImagePath = selectedRecord?.frontImagePath;
    final sideImagePath = selectedRecord?.sideImagePath;
    final gap = healthDp(context, 10);

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = (constraints.maxWidth - gap) / 2;
        return Row(
          children: [
            SizedBox(
              width: side,
              height: side,
              child: _buildImageContainer('정면사진', frontImagePath),
            ),
            SizedBox(width: gap),
            SizedBox(
              width: side,
              height: side,
              child: _buildImageContainer('측면사진', sideImagePath),
            ),
          ],
        );
      },
    );
  }

  Widget _buildImageContainer(String label, String? imagePath) {
    final raw = imagePath?.trim();
    final networkUrl = (raw != null &&
            raw.isNotEmpty &&
            (ImageUrlHelper.isRemoteImageUrl(raw) ||
                raw.startsWith('/api/') ||
                raw.contains('weight_images') ||
                raw.contains('data/weight')))
        ? ImageUrlHelper.getImageUrl(raw)
        : null;
    final localPath = (!kIsWeb &&
            raw != null &&
            raw.isNotEmpty &&
            networkUrl == null &&
            ImagePickerUtils.isImageFileExists(raw))
        ? raw
        : null;
    final blobUrl =
        kIsWeb && raw != null && raw.startsWith('blob:') ? raw : null;
    final hasImage = networkUrl != null || localPath != null || blobUrl != null;

    return GestureDetector(
      onTap: hasImage
          ? () => _openBodyPhotoViewer(
                label: label,
                networkUrl: networkUrl,
                blobUrl: blobUrl,
                localPath: localPath,
              )
          : null,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          color: hasImage ? Colors.grey[100] : Colors.grey[200],
          borderRadius: BorderRadius.circular(healthDp(context, 12)),
          border: Border.all(
            color: hasImage ? Colors.grey[300]! : Colors.grey[200]!,
            width: healthDp(context, 1),
          ),
        ),
        child: hasImage
            ? ClipRRect(
                borderRadius: BorderRadius.circular(healthDp(context, 12)),
                child: (networkUrl != null || blobUrl != null)
                    ? Image.network(
                        networkUrl ?? blobUrl!,
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) {
                          return _buildImagePlaceholder(label);
                        },
                      )
                    : Image.file(
                        File(localPath!),
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) {
                          return _buildImagePlaceholder(label);
                        },
                      ),
              )
            : _buildImagePlaceholder(label),
      ),
    );
  }

  Widget _buildImagePlaceholder(String label) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.photo_outlined,
          size: healthDp(context, 40),
          color: Colors.grey[400],
        ),
        SizedBox(height: healthDp(context, 8)),
        Text(
          label,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: healthSp(context, 12),
            color: Colors.grey[600],
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  void _openBodyPhotoViewer({
    required String label,
    String? networkUrl,
    String? blobUrl,
    String? localPath,
  }) {
    final remote = networkUrl ?? blobUrl;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.9),
      builder: (ctx) {
        return GestureDetector(
          onTap: () => Navigator.of(ctx).pop(),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: remote != null
                          ? Image.network(
                              remote,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white54,
                                size: healthDp(context, 48),
                              ),
                            )
                          : Image.file(
                              File(localPath!),
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white54,
                                size: healthDp(context, 48),
                              ),
                            ),
                    ),
                  ),
                  Positioned(
                    top: healthDp(context, 8),
                    left: healthDp(context, 16),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: healthSp(context, 14),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Positioned(
                    top: healthDp(context, 4),
                    right: healthDp(context, 8),
                    child: IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(
                        Icons.close,
                        color: Colors.white,
                        size: healthDp(context, 24),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
