import { useState, useEffect, useCallback } from 'react';
import { useAuth } from '../../context/AuthContext';
import {
  type StaffClient,
  type CalendarCandidateData,
  type Approver,
  type CalendarApprovalTally,
  StaffApiClientError,
} from '../../api/client';

export interface UseCalendarCandidateOptions {
  client?: StaffClient;
  token?: string;
}

export function useCalendarCandidate(options?: UseCalendarCandidateOptions) {
  let authContextToken: string | undefined;
  try {
    const auth = useAuth();
    authContextToken = auth.session?.token;
  } catch {
    // Isolated tests or contexts without AuthProvider
  }

  const token = options?.token || authContextToken || '';
  const client = options?.client;

  const [loading, setLoading] = useState(false);
  const [candidate, setCandidate] = useState<CalendarCandidateData | null>(null);
  const [approvers, setApprovers] = useState<Approver[]>([]);
  const [tally, setTally] = useState<CalendarApprovalTally | null>(null);
  const [authorized, setAuthorized] = useState<boolean>(false);
  const [role, setRole] = useState<string | undefined>(undefined);
  const [error, setError] = useState<Error | StaffApiClientError | null>(null);
  const [isForbidden, setIsForbidden] = useState(false);

  const fetchCandidate = useCallback(async () => {
    if (!token || !client) return;
    setLoading(true);
    setError(null);
    setIsForbidden(false);

    try {
      const res = await client.getCalendarCandidates(token);
      setAuthorized(Boolean(res.authorized));
      setRole(res.role);
      setCandidate(res.candidate);
      const approverList = res.approvers || res.tally?.approvers || [];
      setApprovers(approverList);
      setTally(
        res.tally || {
          count: approverList.length,
          approvers: approverList,
          authorized: Boolean(res.authorized),
        }
      );
    } catch (err: unknown) {
      if (err instanceof StaffApiClientError && err.status === 403) {
        setIsForbidden(true);
      }
      setError(err instanceof Error ? err : new Error(String(err)));
    } finally {
      setLoading(false);
    }
  }, [token, client]);

  useEffect(() => {
    fetchCandidate();
  }, [fetchCandidate]);

  return {
    candidate,
    approvers,
    tally,
    authorized,
    role,
    loading,
    error,
    isForbidden,
    refetch: fetchCandidate,
    setApprovers,
    setTally,
    setAuthorized,
  };
}

export function useApproveCandidate(
  client?: StaffClient,
  token?: string,
  onSuccess?: () => void | Promise<void>
) {
  let authContextToken: string | undefined;
  try {
    const auth = useAuth();
    authContextToken = auth.session?.token;
  } catch {
    // Optional
  }

  const effectiveToken = token || authContextToken || '';
  const [isApproving, setIsApproving] = useState(false);
  const [error, setError] = useState<Error | null>(null);

  const approve = useCallback(
    async (candidateHash: string, evidence?: string) => {
      if (!effectiveToken || !client) return null;
      setIsApproving(true);
      setError(null);
      try {
        const result = await client.approveCalendarCandidate(effectiveToken, candidateHash, evidence);
        if (onSuccess) {
          await onSuccess();
        }
        return result;
      } catch (err: unknown) {
        const parsedErr = err instanceof Error ? err : new Error(String(err));
        setError(parsedErr);
        throw parsedErr;
      } finally {
        setIsApproving(false);
      }
    },
    [effectiveToken, client, onSuccess]
  );

  return {
    approve,
    isApproving,
    error,
  };
}
