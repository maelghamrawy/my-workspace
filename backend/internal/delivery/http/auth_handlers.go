package httpdelivery

import (
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type AuthHandlers struct {
	auth *usecase.AuthUsecase
}

func NewAuthHandlers(auth *usecase.AuthUsecase) *AuthHandlers {
	return &AuthHandlers{auth: auth}
}

func (h *AuthHandlers) Register(c *gin.Context) {
	var req struct {
		Email       string `json:"email"`
		Password    string `json:"password"`
		DisplayName string `json:"display_name"`
		Locale      string `json:"locale"`
		Theme       string `json:"theme"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	pair, err := h.auth.Register(c.Request.Context(), usecase.RegisterInput{
		Email: req.Email, Password: req.Password, DisplayName: req.DisplayName, Locale: req.Locale, Theme: req.Theme,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusCreated, gin.H{
		"user":          userJSON(pair.User),
		"access_token":  pair.AccessToken,
		"refresh_token": pair.RefreshToken,
		"expires_in":    pair.ExpiresIn,
	})
}

func (h *AuthHandlers) Login(c *gin.Context) {
	var req struct {
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	pair, err := h.auth.Login(c.Request.Context(), usecase.LoginInput{Email: req.Email, Password: req.Password})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"user":          userJSON(pair.User),
		"access_token":  pair.AccessToken,
		"refresh_token": pair.RefreshToken,
		"expires_in":    pair.ExpiresIn,
	})
}

func (h *AuthHandlers) Refresh(c *gin.Context) {
	var req struct {
		RefreshToken string `json:"refresh_token"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	pair, err := h.auth.Refresh(c.Request.Context(), req.RefreshToken)
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"access_token":  pair.AccessToken,
		"refresh_token": pair.RefreshToken,
		"expires_in":    pair.ExpiresIn,
	})
}

func (h *AuthHandlers) Me(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	user, err := h.auth.Me(c.Request.Context(), userID)
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, userJSON(user))
}

func (h *AuthHandlers) UpdateMe(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	var req struct {
		DisplayName *string `json:"display_name"`
		Locale      *string `json:"locale"`
		Theme       *string `json:"theme"`
		FCMToken    *string `json:"fcm_token"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	user, err := h.auth.UpdateMe(c.Request.Context(), userID, repository.UpdateUserInput{
		DisplayName: req.DisplayName, Locale: req.Locale, Theme: req.Theme, FCMToken: req.FCMToken,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, userJSON(user))
}
