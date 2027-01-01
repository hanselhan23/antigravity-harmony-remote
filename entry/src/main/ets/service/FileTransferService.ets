import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'FileTransferService';

export interface DownloadProgressInfo {
  active: boolean;
  finishedPendingSave: boolean;
  fileName: string;
  tempFilePath: string;
  percent: number;
  receivedBytes: number;
  totalBytes: number;
}

export interface DownloadCallbacks {
  onProgress: (info: DownloadProgressInfo) => void;
  onFinished: (tempPath: string, fileName: string) => void;
  onFailed: (fileName: string, errorCode: number) => void;
}

export class FileTransferService {
  private static sanitizeFileName(rawName: string, url: string, mimeType: string): string {
    let candidate: string = rawName ? rawName.trim() : '';
    if (candidate.length === 0 && url && url.length > 0) {
      const cleanUrl: string = url.split('?')[0].split('#')[0];
      const lastSlash: number = cleanUrl.lastIndexOf('/');
      if (lastSlash >= 0 && lastSlash < cleanUrl.length - 1) {
        try {
          candidate = decodeURIComponent(cleanUrl.substring(lastSlash + 1)).trim();
        } catch (_err) {
          candidate = cleanUrl.substring(lastSlash + 1).trim();
        }
      }
    }

    // Strip path separators and control characters
    candidate = candidate.replace(/[\\/:*?"<>|\r\n]/g, '_');
    if (candidate.length === 0 || candidate === '.' || candidate === '..') {
      const ext: string = FileTransferService.guessExtension(mimeType);
      candidate = `antigravity_file_${Date.now()}${ext}`;
    } else if (!candidate.includes('.')) {
      const ext: string = FileTransferService.guessExtension(mimeType);
      if (ext.length > 0) {
        candidate = `${candidate}${ext}`;
      }
    }
    return candidate;
  }

  private static guessExtension(mimeType: string): string {
    const lower: string = mimeType ? mimeType.toLowerCase() : '';
    if (lower.includes('presentationml') || lower.includes('pptx')) {
      return '.pptx';
    }
    if (lower.includes('ms-powerpoint') || lower.includes('powerpoint')) {
      return '.ppt';
    }
    if (lower.includes('pdf')) {
      return '.pdf';
    }
    if (lower.includes('wordprocessingml')) {
      return '.docx';
    }
    if (lower.includes('spreadsheetml')) {
      return '.xlsx';
    }
    if (lower.includes('png')) {
      return '.png';
    }
    if (lower.includes('jpeg') || lower.includes('jpg')) {
      return '.jpg';
    }
    if (lower.includes('zip')) {
      return '.zip';
    }
    if (lower.includes('markdown')) {
      return '.md';
    }
    if (lower.includes('json')) {
      return '.json';
    }
    if (lower.includes('text/plain')) {
      return '.txt';
    }
    return '';
  }

  static formatBytes(bytes: number): string {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  private static ensureDownloadCacheDir(context: common.Context): string {
    const dir: string = `${context.cacheDir}/web_downloads`;
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir);
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'ensureDownloadCacheDir warning: %{public}s', JSON.stringify(err));
    }
    return dir;
  }

  static createDownloadDelegate(
    context: common.Context,
    callbacks: DownloadCallbacks,
    onActiveItemChanged: (item: webview.WebDownloadItem | null) => void
  ): webview.WebDownloadDelegate {
    const delegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();
    let currentFileName: string = '';
    let currentTempPath: string = '';

    delegate.onBeforeDownload((item: webview.WebDownloadItem) => {
      try {
        const suggested: string = item.getSuggestedFileName();
        const url: string = item.getUrl();
        const mime: string = item.getMimeType();
        currentFileName = FileTransferService.sanitizeFileName(suggested, url, mime);

        const dir: string = FileTransferService.ensureDownloadCacheDir(context);
        currentTempPath = `${dir}/${Date.now()}_${currentFileName}`;

        onActiveItemChanged(item);
        callbacks.onProgress({
          active: true,
          finishedPendingSave: false,
          fileName: currentFileName,
          tempFilePath: currentTempPath,
          percent: 0,
          receivedBytes: 0,
          totalBytes: item.getTotalBytes()
        });

        hilog.info(DOMAIN, TAG, 'Starting download: %{public}s -> %{public}s', currentFileName, currentTempPath);
        item.start(currentTempPath);
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'onBeforeDownload failed: %{public}s', JSON.stringify(err));
        onActiveItemChanged(null);
        callbacks.onFailed(currentFileName.length > 0 ? currentFileName : '文件', -1);
      }
    });

    delegate.onDownloadUpdated((item: webview.WebDownloadItem) => {
      try {
        callbacks.onProgress({
          active: true,
          finishedPendingSave: false,
          fileName: currentFileName.length > 0 ? currentFileName : item.getSuggestedFileName(),
          tempFilePath: currentTempPath,
          percent: Math.max(0, Math.min(100, item.getPercentComplete())),
          receivedBytes: item.getReceivedBytes(),
          totalBytes: item.getTotalBytes()
        });
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'onDownloadUpdated warning: %{public}s', JSON.stringify(err));
      }
    });

    delegate.onDownloadFinish((item: webview.WebDownloadItem) => {
      onActiveItemChanged(null);
      const finalPath: string = item.getFullPath() && item.getFullPath().length > 0
        ? item.getFullPath()
        : currentTempPath;
      const finalName: string = currentFileName.length > 0
        ? currentFileName
        : FileTransferService.sanitizeFileName(item.getSuggestedFileName(), item.getUrl(), item.getMimeType());
      hilog.info(DOMAIN, TAG, 'Download finished: %{public}s at %{public}s', finalName, finalPath);
      callbacks.onFinished(finalPath, finalName);
    });

    delegate.onDownloadFailed((item: webview.WebDownloadItem) => {
      onActiveItemChanged(null);
      const errCode: number = item.getLastErrorCode();
      hilog.error(DOMAIN, TAG, 'Download failed: %{public}s code=%{public}d', currentFileName, errCode);
      FileTransferService.cleanupTempFile(currentTempPath);
      callbacks.onFailed(currentFileName.length > 0 ? currentFileName : '文件', errCode);
    });

    return delegate;
  }

  static async saveTempFileToPhone(
    context: common.Context,
    tempPath: string,
    fileName: string
  ): Promise<boolean> {
    if (!tempPath || tempPath.length === 0) {
      return false;
    }
    try {
      const saveOptions: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [fileName];

      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const savedUris: Array<string> = await docPicker.save(saveOptions);
      if (!savedUris || savedUris.length === 0) {
        // User canceled save dialog; keep temp file so they can retry from banner
        return false;
      }

      const targetUri: string = savedUris[0];
      const srcFile: fileIo.File = fileIo.openSync(tempPath, fileIo.OpenMode.READ_ONLY);
      const dstFile: fileIo.File = fileIo.openSync(
        targetUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC
      );
      try {
        fileIo.copyFileSync(srcFile.fd, dstFile.fd);
      } finally {
        fileIo.closeSync(srcFile);
        fileIo.closeSync(dstFile);
      }

      FileTransferService.cleanupTempFile(tempPath);
      hilog.info(DOMAIN, TAG, 'Saved downloaded file to phone: %{public}s', fileName);
      return true;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'saveTempFileToPhone failed: %{public}s', JSON.stringify(err));
      return false;
    }
  }

  static cleanupTempFile(tempPath: string): void {
    if (!tempPath || tempPath.length === 0) {
      return;
    }
    try {
      if (fileIo.accessSync(tempPath)) {
        fileIo.unlinkSync(tempPath);
      }
    } catch (_err) {
      // Ignore cleanup failure
    }
  }

  static async handleWebFileSelector(
    context: common.Context,
    event: OnShowFileSelectorEvent
  ): Promise<void> {
    try {
      const selectOptions: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      const mode: FileSelectorMode = event.fileSelector.getMode();
      selectOptions.maxSelectNumber = mode === FileSelectorMode.FileOpenMultipleMode ? 9 : 1;

      const acceptTypes: Array<string> = event.fileSelector.getAcceptType();
      if (acceptTypes && acceptTypes.length > 0) {
        const suffixes: Array<string> = [];
        for (let i = 0; i < acceptTypes.length; i++) {
          const item: string = acceptTypes[i].trim();
          if (item.startsWith('.')) {
            suffixes.push(item);
          }
        }
        if (suffixes.length > 0) {
          selectOptions.fileSuffixFilters = suffixes;
        }
      }

      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const selectedUris: Array<string> = await docPicker.select(selectOptions);
      if (selectedUris && selectedUris.length > 0) {
        event.result.handleFileList(selectedUris);
      } else {
        event.result.handleFileList([]);
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'handleWebFileSelector failed: %{public}s', JSON.stringify(err));
      event.result.handleFileList([]);
    }
  }
}
