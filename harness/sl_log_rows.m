function X = sl_log_rows(X, ncol)
%SL_LOG_ROWS Normalise a To Workspace 'Array' log to (time x ncol).
X = squeeze(X);
if size(X, 2) ~= ncol && size(X, 1) == ncol, X = X'; end
end
